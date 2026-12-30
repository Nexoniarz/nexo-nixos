# nexo-accounts — add, edit and remove user accounts (TUI).
#
#   nexo-accounts                 edit this machine's accounts, then rebuild
#   nexo-accounts --file F --passwords P [--host H]
#                                 installer mode: edit F, write "user:password"
#                                 lines to P, no rebuild
#
# Accounts live in hosts/<host>/accounts.json (see core/system/users.nix).
# Passwords never go there: they're set with chpasswd after the rebuild.
set -euo pipefail

PRIMARY=nexoniarz   # default main account; accounts.json "main" overrides it
flake=${NEXO_FLAKE:-/etc/nixos}
host=$(hostname)
file=""
pwfile=""

while [ $# -gt 0 ]; do
  case $1 in
    --file) file=$2; shift ;;
    --passwords) pwfile=$2; shift ;;
    --host) host=$2; shift ;;
    -h|--help) echo "usage: nexo-accounts [--file accounts.json --passwords FILE [--host NAME]]"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done
installer=false
[ -n "$pwfile" ] && installer=true
[ -n "$file" ] || file="$flake/hosts/$host/accounts.json"

if [ "$(id -u)" != 0 ]; then
  exec sudo --preserve-env=NEXO_FLAKE "$0" "$@"
fi
$installer || [ -d "$(dirname "$file")" ] || { echo "No preset hosts/$host in $flake" >&2; exit 1; }

# ── look (Catppuccin Mocha, same as the installer) ───────────────────────────
export GUM_CHOOSE_CURSOR_FOREGROUND="#89b4fa" GUM_CHOOSE_SELECTED_FOREGROUND="#a6e3a1"
export GUM_CHOOSE_HEADER_FOREGROUND="#cba6f7" GUM_CHOOSE_ITEM_FOREGROUND="#cdd6f4"
export GUM_INPUT_CURSOR_FOREGROUND="#89b4fa" GUM_INPUT_PROMPT_FOREGROUND="#cba6f7"
export GUM_INPUT_HEADER_FOREGROUND="#cba6f7"
export GUM_CONFIRM_PROMPT_FOREGROUND="#cba6f7" GUM_CONFIRM_SELECTED_BACKGROUND="#89b4fa"
export GUM_CONFIRM_SELECTED_FOREGROUND="#1e1e2e" GUM_CONFIRM_UNSELECTED_BACKGROUND="#313244"
info() { gum style --foreground "#a6adc8" "$*"; }
ok()   { gum style --foreground "#a6e3a1" "✔ $*"; }
warn() { gum style --foreground "#f9e2af" "! $*" >&2; }
err()  { gum style --foreground "#f38ba8" "✘ $*" >&2; }

# ── state ────────────────────────────────────────────────────────────────────
DEFAULT='{"main": "'$PRIMARY'", "autologin": null, "users": {"'$PRIMARY'": {"description": "Nexoniarz",
  "admin": true, "shell": "zsh", "apps": "all", "groups": ["fuse", "i2c", "plugdev"]}}}'
fresh=false
if [ -s "$file" ]; then
  json=$(jq -c . "$file")
else
  json=$(jq -c . <<<"$DEFAULT")
  fresh=true
fi
PRIMARY=$(jq -r '.main // "nexoniarz"' <<<"$json")
json=$(jq -c --arg p "$PRIMARY" '.main = $p' <<<"$json")
original=$json
declare -A PASSWORDS=()   # pending passwords, set after the rebuild
STATUS=""                 # message shown above the menu until the next action
LOGFILE=/tmp/nexo-accounts.log
log() { echo "$(date +%T) $*" >> "$LOGFILE" 2>/dev/null || true; }
log "start installer=$installer file=$file host=$host"
removed=()
if $installer && [ -s "$pwfile" ]; then
  while IFS=: read -r u pw; do
    [ -n "$u" ] && PASSWORDS[$u]=$pw
  done < "$pwfile"
fi

# Optional groups people can be put in, with what they're for.
GROUP_CHOICES=(
  "libvirtd   virtual machines (virt-manager)"
  "i2c        monitor brightness over DDC (ddcutil)"
  "plugdev    USB gadgets: SDR / Kinect / ..."
  "fuse       FUSE mounts (gocryptfs vault)"
  "dialout    serial ports, microcontrollers"
  "scanner    scanners"
  "lp         printer administration"
)

jget() { jq -r "$1" <<<"$json"; }
jset() { json=$(jq -c "$@" <<<"$json"); }
users() { # main account first
  local l; l=$(jget '.users | keys[]')
  grep -x "$PRIMARY" <<<"$l" || true
  grep -vx "$PRIMARY" <<<"$l" || true
}
exists_on_system() { getent passwd "$1" >/dev/null 2>&1; }

summary() { # user -> one line
  jq -r --arg u "$1" --arg p "$PRIMARY" --arg auto "$(jget '.autologin // ""')" '
    .users[$u] as $a
    | "\($u)\t\($a.description // "")\t"
      + (if ($a.admin // false) then "admin" else "standard" end)
      + " · \($a.shell // "zsh") · \($a.apps // "basic") apps"
      + (if ($a.groups // []) != [] then " · " + (($a.groups) | join(",")) else "" end)
      + (if $u == $p then "  (main)" else "" end)
      + (if $u == $auto then "  (autologin)" else "" end)' <<<"$json" |
    awk -F'\t' '{ printf "%-14s %-18s %s", $1, $2, $3 }'
  if $installer; then
    if [ -n "${PASSWORDS[$1]:-}" ]; then printf '  🔑'; else printf '  ⚠ no password'; fi
  fi
}

ask_password() { # prompt -> stdout
  local a b
  while true; do
    a=$(gum input --password --header "$1" --placeholder "password") || return 1
    [ -n "$a" ] || { warn "Empty — try again."; continue; }
    b=$(gum input --password --header "Repeat it" --placeholder "password") || return 1
    [ "$a" = "$b" ] && { printf '%s' "$a"; return 0; }
    warn "They don't match — try again."
  done
}

valid_name() {
  [[ $1 =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || { err "Use lowercase letters, digits, - and _ (max 32), starting with a letter."; return 1; }
  case $1 in root|nobody|daemon|bin|sys|nixbld|messagebus|systemd-*|sshd|polkituser|lightdm|nexo-greeter)
    err "'$1' is a system name."; return 1 ;;
  esac
  if [ "$(jq -r --arg u "$1" '.users | has($u)' <<<"$json")" = true ]; then
    err "'$1' already exists."; return 1
  fi
  return 0
}

# ── editors ──────────────────────────────────────────────────────────────────
pick_shell() { # current -> stdout
  gum choose --header "Login shell" --selected "$1" zsh bash fish
}
pick_apps() { # current -> stdout ("all" or "basic")
  # No commas in labels: gum's --selected splits on them.
  local all="all     everything $PRIMARY has: Blender / GIMP / dev tools / games"
  local basic="basic   only the system-wide apps: browser / office / media"
  local c
  c=$(gum choose --header "Apps" --selected "$( [ "$1" = all ] && echo "$all" || echo "$basic")" "$all" "$basic") || return 1
  echo "${c%% *}"
}
pick_groups() { # user -> JSON array
  local cur sel=() g picked
  cur=$(jq -r --arg u "$1" '.users[$u].groups // [] | .[]' <<<"$json")
  for g in "${GROUP_CHOICES[@]}"; do
    grep -qx "${g%% *}" <<<"$cur" && sel+=("$g")
  done
  picked=$(gum choose --no-limit --header "Extra groups (space toggles, enter confirms)" \
    --selected "$(IFS=,; echo "${sel[*]:-}")" "${GROUP_CHOICES[@]}") || true
  # keep groups that aren't in the menu (added by hand)
  { grep -vxF -f <(printf '%s\n' "${GROUP_CHOICES[@]%% *}") <<<"$cur" || true
    [ -n "$picked" ] && awk '{ print $1 }' <<<"$picked"; true; } | jq -R . | jq -sc 'map(select(. != "")) | unique'
}

add_user() {
  local name desc admin shell apps pw
  while true; do
    name=$(gum input --header "Username (login name)" --placeholder "e.g. anna") || return 0
    [ -n "$name" ] || return 0
    valid_name "$name" && break
  done
  desc=$(gum input --header "Full name (shown on the login screen)" --placeholder "${name^}") || return 0
  [ -n "$desc" ] || desc=${name^}
  admin=false
  gum confirm --default=false "Administrator? (can use sudo and change the system)" && admin=true
  shell=$(pick_shell zsh) || return 0
  apps=$(pick_apps basic) || return 0
  pw=$(ask_password "Password for $name") || return 0
  jset --arg u "$name" --arg d "$desc" --argjson a "$admin" --arg s "$shell" --arg p "$apps" \
    '.users[$u] = {description: $d, admin: $a, shell: $s, apps: $p, groups: []}'
  local groups
  groups=$(pick_groups "$name")
  jset --arg u "$name" --argjson g "$groups" '.users[$u].groups = $g'
  PASSWORDS[$name]=$pw
  ok "Added $name (applied when you choose Apply)"
}

edit_user() { # user
  local u=$1 c v
  while true; do
    clear_screen
    gum style --border rounded --border-foreground "#585b70" --padding "0 2" "$(summary "$u")"
    local items=()
    $installer && items+=("Username: $u")
    items+=("Full name" "Administrator: $(jget ".users[\"$u\"].admin // false")"
      "Shell: $(jget ".users[\"$u\"].shell // \"zsh\"")" "Apps: $(jget ".users[\"$u\"].apps // \"basic\"")"
      "Groups" "Password${PASSWORDS[$u]+ (new one pending)}")
    if [ "$u" != "$PRIMARY" ]; then
      [ "$(jget ".users[\"$u\"].admin // false")" = true ] && items+=("Make this the main account")
      items+=("Remove account")
    fi
    items+=("← Back")
    c=$(gum choose --header "Edit $u" "${items[@]}") || return 0
    case $c in
      Username:*)
        while true; do
          v=$(gum input --header "New username for $u" --value "$u") || { v=""; break; }
          [ -z "$v" ] || [ "$v" = "$u" ] && { v=""; break; }
          valid_name "$v" && break
        done
        if [ -n "$v" ]; then
          jset --arg o "$u" --arg n "$v" '.users[$n] = .users[$o] | del(.users[$o])
            | if .main == $o then .main = $n else . end
            | if .autologin == $o then .autologin = $n else . end'
          if [ -n "${PASSWORDS[$u]:-}" ]; then PASSWORDS[$v]=${PASSWORDS[$u]}; unset "PASSWORDS[$u]"; fi
          [ "$u" = "$PRIMARY" ] && PRIMARY=$v
          u=$v
        fi ;;
      "Full name")
        v=$(gum input --header "Full name" --value "$(jget ".users[\"$u\"].description // \"\"")") || continue
        jset --arg u "$u" --arg v "$v" '.users[$u].description = $v' ;;
      Administrator*)
        if [ "$u" = "$PRIMARY" ]; then warn "$PRIMARY stays an admin."; sleep 1; continue; fi
        jset --arg u "$u" '.users[$u].admin = ((.users[$u].admin // false) | not)' ;;
      Shell*)
        v=$(pick_shell "$(jget ".users[\"$u\"].shell // \"zsh\"")") || continue
        jset --arg u "$u" --arg v "$v" '.users[$u].shell = $v' ;;
      Apps*)
        if [ "$u" = "$PRIMARY" ]; then warn "$PRIMARY always has all apps."; sleep 1; continue; fi
        v=$(pick_apps "$(jget ".users[\"$u\"].apps // \"basic\"")") || continue
        jset --arg u "$u" --arg v "$v" '.users[$u].apps = $v' ;;
      Groups)
        v=$(pick_groups "$u")
        jset --arg u "$u" --argjson g "$v" '.users[$u].groups = $g' ;;
      Password*)
        v=$(ask_password "New password for $u") || continue
        PASSWORDS[$u]=$v ;;
      "Make this the main account")
        if gum confirm "Make $u the main account? (all apps, SSH between your machines; $PRIMARY stays an admin)"; then
          jset --arg u "$u" '.main = $u | .users[$u].apps = "all"'
          PRIMARY=$u
          STATUS="$u is now the main account."
        fi ;;
      "Remove account")
        if gum confirm --default=false "Remove $u? (you'll be asked about the home folder after applying)"; then
          jset --arg u "$u" 'del(.users[$u]) | if .autologin == $u then .autologin = null else . end'
          unset "PASSWORDS[$u]"
          exists_on_system "$u" && removed+=("$u")
          return 0
        fi ;;
      *) return 0 ;;
    esac
  done
}

set_autologin() {
  local c
  local list=()
  mapfile -t list < <(users)
  c=$(gum choose --header "Log in automatically as" "nobody (show the login screen)" "${list[@]}") || return 0
  case $c in
    nobody*) jset '.autologin = null' ;;
    *) jset --arg u "$c" '.autologin = $u'
       warn "Anyone who turns this machine on gets $c's desktop (with an encrypted disk: after the disk unlocks)." ;;
  esac
}

clear_screen() {
  clear
  gum style --border double --border-foreground "#89b4fa" --foreground "#cdd6f4" \
    --align center --width 64 --padding "0 2" \
    "$(gum style --foreground '#89b4fa' --bold "👤  Accounts on $host")"
}

# ── apply ────────────────────────────────────────────────────────────────────
missing_passwords() { # new accounts (not on the system yet) without a password
  local u
  for u in $(users); do
    if $installer || ! exists_on_system "$u"; then
      [ -n "${PASSWORDS[$u]:-}" ] || echo "$u"
    fi
  done
}

write_file() {
  mkdir -p "$(dirname "$file")"
  jq . <<<"$json" > "$file"
  local repo
  repo=$(git -c safe.directory='*' -C "$(dirname "$file")" rev-parse --show-toplevel 2>/dev/null || true)
  [ -n "$repo" ] && git -c safe.directory='*' -C "$repo" add -- "$file"
  return 0
}

apply() {
  local miss u pw
  miss=$(missing_passwords)
  if [ -n "$miss" ]; then
    log "apply: missing passwords for: $(echo "$miss" | tr '\n' ' ')"
    if $installer; then
      for u in $miss; do
        pw=$(ask_password "$u has no password yet — set one") || { STATUS="Not finished: $u still needs a password."; return 1; }
        PASSWORDS[$u]=$pw
      done
    else
      STATUS="New accounts need a password first: $(echo "$miss" | tr '\n' ' ')(edit them → Password)"
      return 1
    fi
  fi
  write_file || { STATUS="Could not write $file"; log "apply: write failed"; return 1; }

  if $installer; then
    local u
    umask 077
    for u in "${!PASSWORDS[@]}"; do printf '%s:%s\n' "$u" "${PASSWORDS[$u]}"; done > "$pwfile" ||
      { STATUS="Could not write $pwfile"; log "apply: pwfile write failed"; return 1; }
    log "apply: ok, accounts: $(jget '.users | keys | join(" ")')"
    return 0
  fi

  if [ "$json" != "$original" ]; then
    gum style --foreground "#89b4fa" --bold "Rebuilding $host..."
    nixos-rebuild switch --flake "$flake#$host" || { err "Rebuild failed — accounts.json is saved, fix and run nexo-rebuild."; exit 1; }
  fi
  local u
  for u in "${!PASSWORDS[@]}"; do
    printf '%s:%s\n' "$u" "${PASSWORDS[$u]}" | chpasswd && ok "Password set for $u"
  done
  for u in "${removed[@]}"; do
    [ -d "/home/$u" ] || continue
    if gum confirm --default=false "Delete /home/$u too? (all of $u's files, cannot be undone)"; then
      rm -rf --one-file-system "/home/${u:?}" && ok "Deleted /home/$u"
    else
      info "Kept /home/$u"
    fi
  done
  ok "Done."
  if [ -n "$(git -c safe.directory='*' -C "$flake" status --porcelain -- "$file" 2>/dev/null)" ]; then
    info "Remember to commit it:  cd $flake && sudo git commit -m \"$host: accounts\" && sudo git push"
  fi
  return 0
}

# ── main menu ────────────────────────────────────────────────────────────────
save_installer_state() { # keep edits and typed passwords for when we come back
  write_file
  local u
  ( umask 077
    for u in "${!PASSWORDS[@]}"; do printf '%s:%s\n' "$u" "${PASSWORDS[$u]}"; done > "$pwfile" )
}
go_back() { save_installer_state; log "back"; exit 10; }

choose_main_account() { # installer, fresh: pick the main username + full name
  local name desc old=$PRIMARY
  clear_screen
  info "The main account is the admin: it gets all the apps and SSH between your machines."
  while true; do
    name=$(gum input --header "Main account username (Esc goes back)" --value "$old" --placeholder "$old") || exit 10
    name=${name:-$old}
    [ "$name" = "$old" ] && break
    valid_name "$name" && break
  done
  desc=$(gum input --header "Full name (shown on the login screen)" \
    --value "$( [ "$name" = "$old" ] && jget ".users[\"$old\"].description" || echo "${name^}")") || exit 10
  jset --arg o "$old" --arg n "$name" --arg d "${desc:-${name^}}" \
    '.users[$n] = (.users[$o] + {description: $d}) | if $o != $n then del(.users[$o]) else . end | .main = $n'
  PRIMARY=$name
}

if $installer; then
  $fresh && choose_main_account
  if [ -z "${PASSWORDS[$PRIMARY]:-}" ]; then
    clear_screen
    PASSWORDS[$PRIMARY]=$(ask_password "Password for $PRIMARY (the main account)") || go_back
  fi
fi
while true; do
  clear_screen
  $installer && info "Add or edit accounts, then choose ✔ Continue to go on with the install."
  if ! $installer && { [ "$json" != "$original" ] || [ ${#PASSWORDS[@]} -gt 0 ]; }; then
    info "Changes not applied yet — choose ✔ Apply."
  fi
  if [ -n "$STATUS" ]; then err "$STATUS"; STATUS=""; fi
  menu=()
  while read -r u; do
    [ -n "$u" ] && menu+=("  $(summary "$u")")
  done < <(users)
  menu+=("＋ Add account" "⏻ Autologin: $(jget '.autologin // "off"')")
  if $installer; then menu+=("✔ Continue" "← Back"); else menu+=("✔ Apply (rebuild)" "✘ Quit without changes"); fi
  choice=$(gum choose --header "Choose an account to edit, or an action" "${menu[@]}") ||
    { if $installer; then choice="← Back"; else choice="✘ Quit"; fi; }
  log "menu: ${choice:0:40}"
  case $choice in
    "＋ Add account") add_user ;;
    "⏻ Autologin"*) set_autologin ;;
    "✔ "*) apply && break ;;
    "← Back") go_back ;;
    "✘ "*)
      if $installer; then continue; fi
      if [ "$json" = "$original" ] && [ ${#PASSWORDS[@]} = 0 ] ||
         gum confirm --default=false "Throw away the changes?"; then
        exit 0
      fi ;;
    *) u=$(awk '{ print $1 }' <<<"$choice"); edit_user "$u" ;;
  esac
done
