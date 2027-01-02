# nexo-update — update this machine's NixOS and its config (TUI).
#
#   nexo-update                     menu
#   nexo-update --full   [when]     latest config from GitHub + newest packages + Flatpaks
#   nexo-update --config [when]     latest config from GitHub, same packages
#   nexo-update --local  [when]     rebuild what's in /etc/nixos now
#   nexo-update --undo              back to the previous system
#   nexo-update --connect           link /etc/nixos to the GitHub repo
#   when: --now (default) | --boot (at next boot) | --build (build and show only)
#   -y / --yes                      don't ask (push included)
set -euo pipefail

FLAKE=${NEXO_FLAKE:-/etc/nixos}
REMOTE=${NEXO_REMOTE:-https://github.com/Nexoniarz/nexo-nixos.git}
BRANCH=main
HOST=$(hostname)
LOG=${XDG_RUNTIME_DIR:-/tmp}/nexo-update.log

# Run as the normal user: git and GitHub use your login, sudo only for the switch.
if [ "$(id -u)" = 0 ]; then
  if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    exec sudo -u "$SUDO_USER" --preserve-env=NEXO_FLAKE,NEXO_REMOTE "$0" "$@"
  fi
  echo "Run nexo-update as your normal user; it asks for sudo when it needs it." >&2
  exit 1
fi
ME=$(id -un)

export GUM_CHOOSE_CURSOR_FOREGROUND="#89b4fa" GUM_CHOOSE_SELECTED_FOREGROUND="#a6e3a1"
export GUM_CHOOSE_HEADER_FOREGROUND="#cba6f7" GUM_CHOOSE_ITEM_FOREGROUND="#cdd6f4"
export GUM_INPUT_CURSOR_FOREGROUND="#89b4fa" GUM_INPUT_HEADER_FOREGROUND="#cba6f7"
export GUM_CONFIRM_PROMPT_FOREGROUND="#cba6f7" GUM_CONFIRM_SELECTED_BACKGROUND="#89b4fa"
export GUM_CONFIRM_SELECTED_FOREGROUND="#1e1e2e" GUM_CONFIRM_UNSELECTED_BACKGROUND="#313244"
export GUM_SPIN_SPINNER_FOREGROUND="#f5c2e7" GUM_SPIN_SPINNER=dot
title() { gum style --foreground "#89b4fa" --bold --margin "1 0 0 0" "$*"; }
info()  { gum style --foreground "#a6adc8" "$*"; }
ok()    { gum style --foreground "#a6e3a1" "✔ $*"; }
warn()  { gum style --foreground "#f9e2af" "! $*"; }
err()   { gum style --foreground "#f38ba8" "✘ $*" >&2; }
die()   { err "$*"; exit 1; }
box()   { gum style --border rounded --border-foreground "#585b70" --padding "0 2" --margin "1 0" "$@"; }

YES=false
ask() { $YES || gum confirm "$@"; }

# ── git, as whoever owns /etc/nixos ──────────────────────────────────────────
[ -d "$FLAKE" ] || die "$FLAKE doesn't exist."
[ -d "$FLAKE/hosts/$HOST" ] || die "No preset hosts/$HOST in $FLAKE (is the hostname right?)."
OWNER=$(stat -c %U "$FLAKE")
g() {
  if [ "$OWNER" = "$ME" ]; then git -C "$FLAKE" "$@"
  else sudo git -c safe.directory='*' -C "$FLAKE" "$@"; fi
}
as_owner() { # command... (nix flake update writes flake.lock)
  if [ "$OWNER" = "$ME" ]; then "$@"; else sudo "$@"; fi
}

take_ownership() {
  # The folder and everything in it (a root-owned file inside, e.g. from
  # a rebuild run as root, makes git fail halfway through).
  local foreign=""
  if [ "$OWNER" = "$ME" ]; then
    foreign=$(find "$FLAKE" ! -user "$ME" -print -quit 2>/dev/null || true)
    [ -z "$foreign" ] && return 0
    warn "Some files in $FLAKE aren't yours (e.g. ${foreign#"$FLAKE"/}); git can fail on them."
  else
    warn "$FLAKE belongs to $OWNER. Updates and pushing to GitHub work best when it's yours."
  fi
  if ask "Make $FLAKE yours ($ME)?"; then
    sudo chown -R "$ME:$(id -gn)" "$FLAKE"
    OWNER=$ME
    ok "$FLAKE now belongs to $ME"
  fi
  return 0
}

ensure_identity() { # commits need a name/email; use GitHub's no-reply address when logged in
  [ -n "$(g config user.email || true)" ] && return 0
  local name=$ME email="$ME@$HOST"
  if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
    local info_
    info_=$(gh api user --jq '"\(.login) \(.id)"' 2>/dev/null || true)
    if [ -n "$info_" ]; then
      name=${info_% *}; email="${info_#* }+${info_% *}@users.noreply.github.com"
    fi
  fi
  g config user.name "$name"
  g config user.email "$email"
  return 0
}

has_origin() { g remote get-url origin >/dev/null 2>&1; }

# ── connect /etc/nixos to GitHub ─────────────────────────────────────────────
connect() {
  title "Connect $FLAKE to GitHub"
  local url
  if $YES; then url=$REMOTE; else
    url=$(gum input --header "Repository" --value "$REMOTE") || return 1
  fi
  [ -n "$url" ] || return 1
  local keep
  keep=$(mktemp -d)
  # This machine's own files survive the switch to GitHub's history.
  cp -a "$FLAKE/hosts/$HOST/." "$keep/"
  if [ ! -d "$FLAKE/.git" ]; then g init -q; fi
  if has_origin; then g remote set-url origin "$url"; else g remote add origin "$url"; fi
  info "Fetching $url..."
  g fetch -q origin || die "Could not fetch $url."
  if g rev-parse -q --verify HEAD >/dev/null && g merge-base HEAD "origin/$BRANCH" >/dev/null 2>&1; then
    g branch -q --set-upstream-to="origin/$BRANCH" 2>/dev/null || true
    ok "Already shares history with GitHub."
  else
    # No common history (a copied config): take GitHub's, then put this
    # machine's files back on top.
    g checkout -q -f -B "$BRANCH" "origin/$BRANCH"
    cp -a "$keep/." "$FLAKE/hosts/$HOST/"
    ok "Now following origin/$BRANCH; kept hosts/$HOST."
  fi
  rm -rf "$keep"
  commit_machine_files
  return 0
}

# ── local changes ────────────────────────────────────────────────────────────
commit_machine_files() { # this machine's own files are committed without asking
  ensure_identity
  g add -A -- "hosts/$HOST"
  if ! g diff --cached --quiet -- "hosts/$HOST"; then
    g commit -q -m "$HOST: machine files" -- "hosts/$HOST"
    ok "Saved this machine's files (hosts/$HOST)"
  fi
  return 0
}

save_local_changes() {
  commit_machine_files
  local changes
  changes=$(g status --porcelain)
  [ -z "$changes" ] && return 0
  box "$(echo "Local changes in $FLAKE:"; echo "$changes" | head -20)"
  local msg
  if $YES; then msg="$HOST: local changes"; else
    msg=$(gum input --header "Commit them first — message (Esc cancels)" --value "$HOST: local changes") || exit 1
  fi
  g add -A
  g commit -q -m "${msg:-$HOST: local changes}"
  ok "Committed: $msg"
  return 0
}

pull() {
  has_origin || { warn "$FLAKE isn't connected to GitHub yet."; connect || return 1; }
  info "Getting the latest config..."
  g fetch -q origin || die "Could not reach GitHub (network?)."
  local behind
  behind=$(g rev-list --count "HEAD..origin/$BRANCH" 2>/dev/null || echo 0)
  if [ "$behind" = 0 ]; then
    ok "Config is up to date with GitHub"
    return 0
  fi
  info "$behind new change(s) on GitHub:"
  g log --oneline --no-decorate "HEAD..origin/$BRANCH" | head -15 | sed 's/^/    /'
  if ! g pull -q --rebase origin "$BRANCH"; then
    g rebase --abort 2>/dev/null || true
    die "Your local changes conflict with GitHub's. Nothing was changed. Look at it with: cd $FLAKE && git status"
  fi
  ok "Config updated"
  return 0
}

lock_date() { jq -r '.nodes.nixpkgs.locked.lastModified // 0' "$FLAKE/flake.lock" | xargs -I{} date -d @{} +%F; }

# XPrism's flake inputs point at a release tag; move each to the newest one.
# vYY.MM.NN[.PP], or a New Year release such as v26.12.2027.
newest_tag() { # owner/repo
  git ls-remote --tags --refs "https://github.com/$1.git" 2>/dev/null |
    sed 's|.*refs/tags/||' | grep -E '^v[0-9]{2}\.[0-9]{2}\.([0-9]{2}(\.[0-9]{2})?|20[0-9]{2})$' |
    sort -V | tail -n 1
}

update_xprism() {
  local repo cur new moved=""
  for repo in XPrismOrg/xserver XPrismOrg/xprism-control; do
    cur=$(sed -n "s#.*\"github:$repo\(/\|?ref=\)\(v[0-9.]*\)\".*#\2#p" "$FLAKE/flake.nix")
    [ -n "$cur" ] || continue
    new=$(newest_tag "$repo")
    if [ -z "$new" ]; then
      warn "Could not look up ${repo#*/}'s releases; keeping $cur"
    elif [ "$(printf '%s\n' "$cur" "$new" | sort -V | tail -n 1)" != "$cur" ]; then  # never back
      as_owner sed -i "s#\"github:$repo\(/\|?ref=\)$cur\"#\"github:$repo/$new\"#" "$FLAKE/flake.nix"
      moved="$moved ${repo#*/} ${cur#v} → ${new#v},"
    fi
  done
  XPRISM_MOVED=${moved%,}
  if [ -n "$XPRISM_MOVED" ]; then ok "New XPrism release:$XPRISM_MOVED"; else ok "XPrism is the newest release"; fi
  return 0
}

# NDE follows its newest release like XPrism, and its main branch while it has none.
# novatoolkit, which it is made with, always follows its main branch.
NDE_REPO=Nexoniarz/NexoDesktopEnvironment
locked_rev() { jq -r --arg input "$1" '.nodes[$input].locked.rev // empty' "$FLAKE/flake.lock"; }

update_nde() {
  local cur new before after ntk_before ntk_after
  NDE_MOVED=""
  grep -q "\"github:${NDE_REPO}[/\"]" "$FLAKE/flake.nix" || return 0
  before=$(locked_rev nde)
  ntk_before=$(locked_rev novatoolkit)
  cur=$(sed -n "s|.*\"github:$NDE_REPO/\(v[0-9.]*\)\".*|\1|p" "$FLAKE/flake.nix")
  new=$(newest_tag "$NDE_REPO" || true)
  if [ -n "$new" ] && [ "$new" != "$cur" ]; then
    as_owner sed -i "s|\"github:${NDE_REPO}[^\"]*\"|\"github:$NDE_REPO/$new\"|" "$FLAKE/flake.nix"
  fi
  # --refresh: Nix would otherwise trust what it knew of the branch for up to an hour.
  if ! as_owner nix --extra-experimental-features "nix-command flakes" flake update nde novatoolkit --refresh --flake "$FLAKE" >> "$LOG" 2>&1; then
    g checkout -q -- flake.lock
    [ "$new" = "$cur" ] || as_owner sed -i "s|\"github:${NDE_REPO}[^\"]*\"|\"github:$NDE_REPO${cur:+/$cur}\"|" "$FLAKE/flake.nix"
    warn "Could not get the newest NDE and novatoolkit; keeping ${cur:-${before:0:7}} (see $LOG)"
    return 0
  fi
  after=$(locked_rev nde)
  ntk_after=$(locked_rev novatoolkit)
  if [ "$before" = "$after" ]; then ok "NDE is the newest (${new:-${after:0:7}})"
  else NDE_MOVED=" NDE ${cur:-${before:0:7}} → ${new:-${after:0:7}}"; fi
  if [ "$ntk_before" = "$ntk_after" ]; then ok "novatoolkit is the newest (${ntk_after:0:7})"
  else NDE_MOVED="${NDE_MOVED:+$NDE_MOVED,} novatoolkit ${ntk_before:0:7} → ${ntk_after:0:7}"; fi
  if [ -n "$NDE_MOVED" ]; then ok "New$NDE_MOVED"; fi
  return 0
}

# NexoPass is a release download: release.json holds its version and hash.
NEXOPASS=core/pkgs/nexopass-gui/release.json
update_nexopass() {
  local cur new hash
  NEXOPASS_MOVED=""
  [ -f "$FLAKE/$NEXOPASS" ] || return 0
  cur=$(jq -r .version "$FLAKE/$NEXOPASS")
  new=$(newest_tag Nexoniarz/NexoPass || true)
  new=${new#v}
  if [ -z "$new" ]; then
    warn "Could not look up NexoPass's releases; keeping $cur"
    return 0
  fi
  if [ "$new" = "$cur" ]; then ok "NexoPass is the newest release"; return 0; fi
  # Fails when the tag has no .deb (yet): keep the current version then.
  hash=$(nix --extra-experimental-features "nix-command flakes" store prefetch-file --json \
    "https://github.com/Nexoniarz/NexoPass/releases/download/v$new/nexopass-gui_${new}_amd64.deb" 2>> "$LOG" | jq -r .hash) || hash=""
  if [ -z "$hash" ]; then
    warn "NexoPass $new has no Linux download yet; keeping $cur"
    return 0
  fi
  jq -n --arg version "$new" --arg hash "$hash" '{$version, $hash}' > "$WORK/nexopass.json"
  as_owner cp --no-preserve=mode,ownership "$WORK/nexopass.json" "$FLAKE/$NEXOPASS"
  NEXOPASS_MOVED=" NexoPass $cur → $new"
  ok "New NexoPass release: $cur → $new"
  return 0
}

# Flatpaks live outside the Nix config; they update right away, not at boot.
update_flatpaks() {
  command -v flatpak >/dev/null || return 0
  title "Updating Flatpaks"
  if flatpak update -y --noninteractive 2>&1 | tee -a "$LOG"; then
    ok "Flatpaks are up to date"
  else
    warn "Some Flatpaks didn't update (see $LOG)"
  fi
  return 0
}

update_packages() {
  local before after
  update_xprism
  update_nexopass
  update_nde
  before=$(lock_date)
  as_owner nix --extra-experimental-features "nix-command flakes" flake update --flake "$FLAKE" 2>&1 | tail -n 3 >> "$LOG" ||
    die "nix flake update failed (see $LOG)."
  after=$(lock_date)
  if g diff --quiet -- flake.lock flake.nix "$NEXOPASS"; then
    ok "Packages are already the newest (nixpkgs $after)"
  else
    ensure_identity
    local msg="flake.lock: nixpkgs $before → $after"
    [ "$before" = "$after" ] && msg="flake.lock: update"
    [ -n "$XPRISM_MOVED" ] && msg="$msg;$XPRISM_MOVED"
    [ -n "$NEXOPASS_MOVED" ] && msg="$msg;$NEXOPASS_MOVED"
    [ -n "$NDE_MOVED" ] && msg="$msg;$NDE_MOVED"
    g commit -q -m "$msg" -- flake.lock flake.nix "$NEXOPASS"
    ok "Packages updated: nixpkgs $before → $after"
  fi
  return 0
}

# ── build, show, apply ───────────────────────────────────────────────────────
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
RESULT=$WORK/result

build_job() {
  local attr="$FLAKE#nixosConfigurations.$HOST.config.system.build.toplevel"
  echo "Planning: evaluating the configuration and checking the binary cache..."
  nix --extra-experimental-features "nix-command flakes" build --dry-run "$attr"
  nix --extra-experimental-features "nix-command flakes" build -L --out-link "$RESULT" "$attr"
}

build() {
  local blog=$WORK/build.log done=$WORK/build.done
  if [ -t 1 ] && [ -n "${NEXO_FUN:-}" ] && command -v python3 >/dev/null; then
    ( build_job > "$blog" 2>&1 </dev/null; echo $? > "$done" ) &
    local pid=$!
    python3 "$NEXO_FUN" watch --log "$blog" --done "$done" --title "Building $HOST" || true
    wait "$pid" 2>/dev/null || true
    cat "$blog" >> "$LOG"
    if [ "$(cat "$done" 2>/dev/null || echo 1)" != 0 ]; then
      tail -n 25 "$blog" | gum style --foreground "#f38ba8" --margin "0 2"
      die "Build failed — nothing was changed on this machine. Full log: $LOG"
    fi
  else
    title "Building $HOST"
    build_job 2>&1 | tee -a "$LOG" || die "Build failed — nothing was changed on this machine."
  fi
  ok "Built"
  return 0
}

show_changes() {
  if [ "$(readlink -f "$RESULT")" = "$(readlink -f /run/current-system)" ]; then
    ok "Nothing changes: this is exactly the running system."
    return 1
  fi
  title "What changes"
  nvd diff /run/current-system "$RESULT" 2>/dev/null | sed -n '/^\(<<<\|>>>\)/!p' | tail -n 40 || true
  local cur new
  cur=$(readlink /run/current-system/kernel | sed -n 's|.*linux-\([0-9.]*\).*|\1|p')
  new=$(readlink "$RESULT/kernel" | sed -n 's|.*linux-\([0-9.]*\).*|\1|p')
  if [ -n "$cur" ] && [ "$cur" != "$new" ]; then
    warn "New kernel: $cur → $new (takes effect after a reboot)"
  fi
  return 0
}

apply() { # switch|boot
  # Refresh Windows & co. in the Limine menu; nixos-rebuild picks it up.
  NEXO_FLAKE=$FLAKE nexo-detect-os >/dev/null 2>&1 || true
  commit_machine_files
  title "Applying ($1)"
  if ! sudo nixos-rebuild "$1" --flake "$FLAKE#$HOST" 2>&1 | tee -a "$LOG"; then
    die "Applying failed. The previous system is still there (Limine menu, or: nexo-update --undo)."
  fi
  if [ "$1" = switch ]; then ok "Done — this machine runs the new system now"; else ok "Done — the new system starts at the next boot"; fi
  return 0
}

push() {
  has_origin || return 0
  local ahead
  ahead=$(g rev-list --count "origin/$BRANCH..HEAD" 2>/dev/null || echo 0)
  [ "$ahead" = 0 ] && return 0
  info "$ahead commit(s) here that GitHub doesn't have (package versions / machine files):"
  g log --oneline --no-decorate "origin/$BRANCH..HEAD" | head -10 | sed 's/^/    /'
  if ask "Push to GitHub so your other machines get them?"; then
    if g push -q origin "HEAD:$BRANCH"; then
      ok "Pushed"
    else
      warn "Push failed. Log in once with:  gh auth login   (then run nexo-update again)"
    fi
  fi
  return 0
}

undo() {
  title "Going back to the previous system"
  sudo nixos-rebuild switch --rollback
  ok "Rolled back. (The config in $FLAKE is unchanged; older systems are also in the Limine menu.)"
}

# ── menu ─────────────────────────────────────────────────────────────────────
status_box() {
  local gen nixpkgs cfg remote_line="not connected to GitHub"
  gen=$(readlink /nix/var/nix/profiles/system | sed 's/system-\([0-9]*\)-link/\1/')
  nixpkgs=$(lock_date 2>/dev/null || echo "?")
  cfg=$(g log -1 --format='%h %s' 2>/dev/null || echo "no commits")
  if has_origin; then
    g fetch -q origin 2>/dev/null || true
    local behind ahead
    behind=$(g rev-list --count "HEAD..origin/$BRANCH" 2>/dev/null || echo "?")
    ahead=$(g rev-list --count "origin/$BRANCH..HEAD" 2>/dev/null || echo "?")
    remote_line="GitHub: $behind new for you, $ahead to push"
  fi
  box "$(gum style --bold --foreground '#89b4fa' "nexo-update · $HOST")" "" \
    "System       generation $gen, NixOS $(nixos-version 2>/dev/null | cut -d' ' -f1)" \
    "Packages     nixpkgs from $nixpkgs" \
    "Config       $cfg" \
    "Sync         $remote_line"
}

usage() {
  cat <<'EOF'
nexo-update                     menu
nexo-update --full   [when]     latest config from GitHub + newest packages + Flatpaks
nexo-update --config [when]     latest config from GitHub, same packages
nexo-update --local  [when]     rebuild what's in /etc/nixos now
nexo-update --undo              back to the previous system
nexo-update --connect           link /etc/nixos to the GitHub repo
when: --now (default) | --boot (at next boot) | --build (build and show only)
-y, --yes                       don't ask (also pushes)
EOF
}

MODE="" WHEN=""
while [ $# -gt 0 ]; do
  case $1 in
    --full) MODE=full ;; --config) MODE=config ;; --local) MODE=local ;;
    --undo) MODE=undo ;; --connect) MODE=connect ;;
    --now) WHEN=switch ;; --boot) WHEN=boot ;; --build) WHEN=build ;;
    -y|--yes) YES=true ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see nexo-update --help)" ;;
  esac
  shift
done
: > "$LOG"

if [ -z "$MODE" ]; then
  clear
  status_box
  choices=(
    "⬆  Full update     latest config + newest packages + Flatpaks"
    "⟳  Config only     latest config from GitHub, same package versions"
    "▶  Apply local     rebuild what's in $FLAKE now, nothing downloaded"
    "↶  Undo            go back to the previous system"
  )
  has_origin || choices+=("⚙  Connect         link $FLAKE to GitHub")
  choices+=("✘  Quit")
  c=$(gum choose --header "What do you want to do?" "${choices[@]}") || exit 0
  case $c in
    *"Full update"*) MODE=full ;; *"Config only"*) MODE=config ;; *"Apply local"*) MODE=local ;;
    *Undo*) MODE=undo ;; *Connect*) MODE=connect ;; *) exit 0 ;;
  esac
fi

case $MODE in
  undo) undo; exit 0 ;;
  connect) take_ownership; connect; push; exit 0 ;;
esac

if [ -z "$WHEN" ]; then
  if $YES; then WHEN=switch; else
    c=$(gum choose --header "When should it take effect?" \
      "Now                 switch to it right away" \
      "At next boot        it starts after a reboot (safest for big updates)" \
      "Only build          build it and show what would change") || exit 0
    case $c in Now*) WHEN=switch ;; "At next boot"*) WHEN=boot ;; *) WHEN=build ;; esac
  fi
fi

take_ownership
case $MODE in
  full) save_local_changes; pull; update_packages ;;
  config) save_local_changes; pull ;;
  local) commit_machine_files ;;
esac

build
if ! show_changes && [ "$WHEN" != boot ]; then
  if [ "$MODE" = full ] && [ "$WHEN" != build ]; then update_flatpaks; fi
  push
  exit 0
fi
if [ "$WHEN" = build ]; then
  info "Built only. Apply it with: nexo-update --local --now (or --boot)"
  exit 0
fi
ask "Apply it ($([ "$WHEN" = switch ] && echo now || echo at next boot))?" || { info "Not applied."; exit 0; }
apply "$WHEN"
if [ "$MODE" = full ]; then update_flatpaks; fi
push
if [ "$WHEN" = boot ] && ! $YES && gum confirm --default=false "Reboot now?"; then
  systemctl reboot
fi
