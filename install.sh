#!/usr/bin/env bash
# nexo install — TUI installer for this NixOS configuration.
#
#   From a NixOS live USB:   sudo ./install.sh        (or: sudo nix run .#install)
#   On an installed NixOS:   sudo ./install.sh        -> "Adopt this machine"
#
# Fresh install: pick a preset (nexo-pc / nexo-laptop / nexo-aio, detected
# automatically), a disk, and how to use it: erase it, use free space next to
# Windows, or replace an old Linux while keeping Windows. Btrfs, optional
# LUKS2, Limine with this machine's own Secure Boot keys, other OSes detected.
# Started with `sh install.sh`? This needs bash (arrays, process substitution).
if [ -z "${BASH_VERSION:-}" ] || (shopt -qo posix 2>/dev/null); then
  exec bash "$0" "$@"
fi
set -euo pipefail

export LC_ALL=C.UTF-8 LANG=C.UTF-8
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
T=${NEXO_TMP:-/tmp}
LOG=$T/nexo-install.log
STATE=$T/nexo-install.state             # variables steps hand back (they run in subshells)
ACCOUNTS=$T/nexo-install.accounts.json
PASSWORDS=$T/nexo-install.passwords     # user:password lines, root-only, shredded after use
MNT=/mnt
ESP_MIB=2048             # Limine keeps kernels + initrds on the ESP
MIN_ROOT_GIB=40
CRYPT_NAME=cryptroot

ESP_TYPE=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
MSR_TYPE=e3c9e316-0b5c-4db8-817d-f92df00215ae
WINRE_TYPE=de94bba4-06d1-4d40-a16a-bfd50179d6ac
BASICDATA_TYPE=ebd0a0a2-b9e5-4433-87c0-68b6b72699c7
LINUXFS_TYPE=0fc63daf-8483-4772-8e79-3d69d8477de4
LINUXSWAP_TYPE=0657fd6d-a4ab-43c4-84e5-0933c84b4f4f
LINUXHOME_TYPE=933ac7e1-2eb4-4f13-b844-0e14e2aef915
LINUXROOT_TYPE=4f68bce3-e8cd-4db1-96e7-fbcaf984b709

# ── bootstrap ────────────────────────────────────────────────────────────────
if [ "$(id -u)" != 0 ]; then
  exec sudo -E bash "$0" "$@"
fi

NEEDED=(python3 gum parted sgdisk cryptsetup mkfs.btrfs mkfs.fat jq git sbctl lspci efibootmgr partprobe wipefs blkid findmnt)
missing=false
for c in "${NEEDED[@]}"; do command -v "$c" >/dev/null || missing=true; done
if $missing; then
  if [ -n "${NEXO_BOOTSTRAPPED:-}" ]; then
    echo "Still missing tools after bootstrap: ${NEEDED[*]}" >&2; exit 1
  fi
  echo "Fetching installer tools (gum, parted, cryptsetup, sbctl...)..."
  export NEXO_BOOTSTRAPPED=1
  exec nix --extra-experimental-features "nix-command flakes" shell \
    nixpkgs#python3 nixpkgs#gum nixpkgs#parted nixpkgs#gptfdisk nixpkgs#cryptsetup nixpkgs#btrfs-progs \
    nixpkgs#dosfstools nixpkgs#jq nixpkgs#git nixpkgs#sbctl nixpkgs#pciutils \
    nixpkgs#efibootmgr nixpkgs#util-linux nixpkgs#ntfs3g \
    --command bash "$0" "$@"
fi

# Always have a log, and never stop silently: anything that trips `set -e`
# says where it happened, on screen and in the log.
echo "── $(date '+%F %T') nexo install started" >> "$LOG"
set -E
on_error() { # exit-code line command
  local msg="installer stopped at line $2: $3 (exit $1)"
  echo "$msg" >> "$LOG"
  printf '\n\033[31m✘ %s\033[0m\n  log: %s\n' "$msg" "$LOG" >&2
}
trap 'on_error $? $LINENO "$BASH_COMMAND"' ERR

# Never leave typed passwords lying around in /tmp.
trap 'shred -u "$PASSWORDS" 2>/dev/null || rm -f "$PASSWORDS"' EXIT

# ── look & feel (Catppuccin Mocha) ───────────────────────────────────────────
export GUM_CHOOSE_CURSOR_FOREGROUND="#89b4fa" GUM_CHOOSE_SELECTED_FOREGROUND="#a6e3a1"
export GUM_CHOOSE_HEADER_FOREGROUND="#cba6f7" GUM_CHOOSE_ITEM_FOREGROUND="#cdd6f4"
export GUM_INPUT_CURSOR_FOREGROUND="#89b4fa" GUM_INPUT_PROMPT_FOREGROUND="#cba6f7"
export GUM_INPUT_HEADER_FOREGROUND="#cba6f7"
export GUM_CONFIRM_PROMPT_FOREGROUND="#cba6f7" GUM_CONFIRM_SELECTED_BACKGROUND="#89b4fa"
export GUM_CONFIRM_SELECTED_FOREGROUND="#1e1e2e" GUM_CONFIRM_UNSELECTED_BACKGROUND="#313244"
export GUM_SPIN_SPINNER_FOREGROUND="#f5c2e7" GUM_SPIN_SPINNER=dot

title() { gum style --foreground "#89b4fa" --bold --margin "1 0 0 0" "$*"; }
info()  { gum style --foreground "#a6adc8" "$*"; }
ok()    { gum style --foreground "#a6e3a1" "✔ $*"; }
warn()  { gum style --foreground "#f9e2af" "! $*"; }
err()   { gum style --foreground "#f38ba8" "✘ $*" >&2; }
die()   { err "$*"; echo "  log: $LOG" >&2; exit 1; }
box()   { gum style --border rounded --border-foreground "#585b70" --padding "1 2" --margin "1 0" "$@"; }

FUN="$REPO/installer/fun.py"

banner() {
  [ -t 1 ] && python3 "$FUN" intro 2>/dev/null || true
  clear
  gum style --border double --border-foreground "#89b4fa" --foreground "#cdd6f4" \
    --align center --width 60 --padding "1 4" --margin "1 2" \
    "$(gum style --foreground '#89b4fa' --bold '❄  nexo install')" \
    "" "NixOS · Limine · Secure Boot · Btrfs" \
    "$(gum style --foreground '#7f849c' "$(cd "$REPO" && git rev-parse --short HEAD 2>/dev/null || echo 'local copy')")"
}

# Run a step quietly with a spinner; on failure show the log tail.
# The step runs in a background subshell so `set -e` really applies inside
# it (bash ignores -e in functions called from `if`/`||`). Variables it
# wants to keep are written to $STATE with `keep`, and read back here.
keep() { declare -p "$@" | sed "s/^declare /declare -g /" >> "$STATE"; }
step() { # description command...
  local desc=$1 pid rc=0; shift
  echo "── $desc: $*" >> "$LOG"
  ( trap - ERR; set -euo pipefail; "$@" ) >>"$LOG" 2>&1 </dev/null &
  pid=$!
  gum spin --title "$desc..." -- bash -c "while kill -0 $pid 2>/dev/null; do sleep 0.2; done" || true
  wait "$pid" || rc=$?
  # shellcheck disable=SC1090
  [ -s "$STATE" ] && . "$STATE"
  if [ "$rc" = 0 ]; then
    ok "$desc"
  else
    err "$desc failed (exit $rc)"
    tail -n 25 "$LOG" | gum style --foreground "#f38ba8" --margin "0 2"
    exit 1
  fi
}

settle() { partprobe "$1" 2>/dev/null || true; udevadm settle 2>/dev/null || sleep 2; }
gib() { awk -v b="$1" 'BEGIN { printf "%.1f GiB", b / 1073741824 }'; }

ask_password() { # prompt -> stdout (asks twice)
  local a b
  while true; do
    a=$(gum input --password --header "$1" --placeholder "password") || return 1
    [ -n "$a" ] || { warn "Empty — try again." >&2; continue; }
    b=$(gum input --password --header "Repeat it" --placeholder "password") || return 1
    [ "$a" = "$b" ] && { printf '%s' "$a"; return; }
    warn "They don't match — try again." >&2
  done
}

# ── long builds: live progress screen + Dependency Dash ─────────────────────
# The build job prints a dry run first ("these N derivations will be built",
# "these M paths will be fetched"); the live screen reads the totals from it.
dry_run() { # nix build args...
  echo "Planning: evaluating the configuration and checking the binary cache..."
  nix --extra-experimental-features "nix-command flakes" build --dry-run "$@"
}

fun_build() { # title command...  — runs the command in the background, shows the fun screen
  local title=$1 blog=$T/nexo-build.log done=$T/nexo-build.done pid rc
  shift
  rm -f "$blog" "$done"
  echo "── $title: $*" >> "$LOG"
  { printf '$'; printf ' %q' "$@"; echo; } > "$blog"
  ( "$@" >> "$blog" 2>&1 </dev/null; echo $? > "$done" ) &
  pid=$!
  if ! python3 "$FUN" watch --log "$blog" --done "$done" --title "$title"; then
    if [ ! -e "$done" ]; then
      # Screen closed early (or couldn't start): keep showing plain output.
      title "$title"
      tail -n +1 -f "$blog" --pid="$pid" || true
    fi
  fi
  wait "$pid" 2>/dev/null || true
  rc=$(cat "$done" 2>/dev/null || echo 1)
  cat "$blog" >> "$LOG"
  if [ "$rc" = 0 ]; then
    ok "$title"
  else
    err "$title failed (exit $rc)"
    tail -n 25 "$blog" | gum style --foreground "#f38ba8" --margin "0 2"
    die "Fix the problem above and run the installer again."
  fi
}

# ── hardware → preset ────────────────────────────────────────────────────────
suggest_preset() {
  local dmi pci
  dmi="$(cat /sys/class/dmi/id/{sys_vendor,product_name,board_name} 2>/dev/null | tr '\n' ' ')"
  pci="$(lspci -nn 2>/dev/null)"
  case "$dmi" in
    *"OptiPlex 7470"*) echo nexo-aio; return ;;
    *FA507*|*"TUF Gaming A15"*) echo nexo-laptop; return ;;
    *"B550 AORUS ELITE AX"*) echo nexo-pc; return ;;
  esac
  if grep -q '1002:1638' <<<"$pci"; then echo nexo-pc       # Cezanne (5700G)
  elif grep -q '1002:1681' <<<"$pci"; then echo nexo-laptop # Rembrandt (680M)
  elif grep -q '8086:3e9[28b]' <<<"$pci"; then echo nexo-aio  # UHD 630
  fi
}

preset_desc() { # first comment line of hosts/<h>/default.nix
  sed -n '1s/^# *//p' "$REPO/hosts/$1/default.nix"
}

# ── wizard ───────────────────────────────────────────────────────────────────
# Every step returns 0 to go on and 1 to go back (← Back or Esc). Choices
# are kept, so going back and forth never loses anything. Each step ends
# with an explicit `return 0`: a stray false test as the last command would
# otherwise end the whole installer under `set -e`.
BACK="← Back"
STEP_NAMES=(Machine Disk "Disk usage" Encryption Accounts "Secure Boot")

clear_step() { # step-index title
  clear
  local i bar=""
  for i in "${!STEP_NAMES[@]}"; do
    if [ "$i" = "$1" ]; then
      bar+="$(gum style --foreground '#1e1e2e' --background '#89b4fa' --bold " ${STEP_NAMES[i]} ")"
    elif [ "$i" -lt "$1" ]; then
      bar+="$(gum style --foreground '#a6e3a1' " ✔ ${STEP_NAMES[i]} ")"
    else
      bar+="$(gum style --foreground '#585b70' " ${STEP_NAMES[i]} ")"
    fi
  done
  echo
  echo "  $bar"
  title "$2"
  info "Esc or '$BACK' returns to the previous step."
  return 0
}

run_steps() { # step functions... — returns 1 when backing out of the first one
  local steps=("$@") i=0
  while [ "$i" -lt ${#steps[@]} ]; do
    if "${steps[i]}"; then
      i=$((i + 1))
    elif [ "$i" -eq 0 ]; then
      return 1
    else
      i=$((i - 1))
    fi
  done
  return 0
}

choose_preset() {
  local suggested labels=() h choice current=""
  suggested=$(suggest_preset || true)
  for h in "$REPO"/hosts/*/default.nix; do
    h=$(basename "$(dirname "$h")")
    local label
    label="$h  ·  $(preset_desc "$h")"
    [ "$h" = "$suggested" ] && label+="  ← this hardware"
    [ "$h" = "${PRESET:-$suggested}" ] && current=$label
    if [ "$h" = "$suggested" ]; then labels=("$label" "${labels[@]}"); else labels+=("$label"); fi
  done
  clear_step 0 "Which machine is this?"
  [ -n "$suggested" ] && info "Detected: $suggested"
  choice=$(gum choose --header "Preset" ${current:+--selected "$current"} "${labels[@]}" "✘ Quit") || return 1
  [ "$choice" = "✘ Quit" ] && return 1
  PRESET=${choice%%  ·*}
  return 0
}

# ── disks ────────────────────────────────────────────────────────────────────
live_disk() { # the USB stick we booted from
  local src
  for m in /iso /run/rootfsbase /nix/.ro-store; do
    src=$(findmnt -no SOURCE "$m" 2>/dev/null | head -n1) || true
    [ -b "${src:-}" ] && { lsblk -no PKNAME -p "$src" | head -n1; return; }
  done
}

parts() { lsblk -rnpo NAME,TYPE "$1" | awk '$2 == "part" { print $1 }'; }

declare -A PART_KIND PART_DESC
scan_disk() { # disk -> fills PART_KIND / PART_DESC for its partitions
  local disk=$1 name parttype fstype size label m os
  while IFS=$'\x1f' read -r name parttype fstype size label; do
    parttype=${parttype,,}
    m=$(mktemp -d)
    os=""
    case "$parttype" in
      "$ESP_TYPE")
        if mount -o ro "$name" "$m" 2>/dev/null; then
          if find "$m" -maxdepth 4 -ipath '*/efi/microsoft/boot/bootmgfw.efi' | grep -q .; then
            PART_KIND[$name]=esp-windows; os="EFI · Windows Boot Manager"
          else
            PART_KIND[$name]=esp; os="EFI · $(find "$m" -mindepth 2 -maxdepth 2 -ipath '*/efi/*' -type d -printf '%f ' 2>/dev/null)"
          fi
          umount "$m"
        else
          PART_KIND[$name]=esp; os="EFI"
        fi ;;
      "$MSR_TYPE") PART_KIND[$name]=windows; os="Microsoft reserved" ;;
      "$WINRE_TYPE") PART_KIND[$name]=windows; os="Windows recovery" ;;
      *)
        case "$fstype" in
          BitLocker) PART_KIND[$name]=windows; os="BitLocker (Windows)" ;;
          ntfs)
            PART_KIND[$name]=data; os="NTFS data"
            if mount -t ntfs3 -o ro "$name" "$m" 2>/dev/null; then
              [ -d "$m/Windows/System32" ] && { PART_KIND[$name]=windows; os="Windows"; }
              umount "$m"
            fi ;;
          vfat|exfat) PART_KIND[$name]=data; os="${fstype^^} data" ;;
          swap) PART_KIND[$name]=linux; os="Linux swap" ;;
          crypto_LUKS) PART_KIND[$name]=linux; os="LUKS encrypted (Linux)" ;;
          ext4|ext3|ext2|btrfs|xfs|f2fs)
            PART_KIND[$name]=linux; os="Linux ($fstype)"
            if mount -o ro "$name" "$m" 2>/dev/null; then
              local r
              for r in "" @ @root root; do
                if [ -e "$m/$r/etc/NIXOS" ]; then os="NixOS ($fstype)"; break; fi
                if [ -f "$m/$r/etc/os-release" ] || [ -f "$m/$r/usr/lib/os-release" ]; then
                  # Read, never source: it's a file from another disk.
                  os="$(cat "$m/$r/usr/lib/os-release" "$m/$r/etc/os-release" 2>/dev/null |
                    sed -n 's/^PRETTY_NAME=//p' | head -n1 | tr -d '"')"
                  os="${os:-Linux} ($fstype)"
                  break
                fi
              done
              umount "$m"
            fi ;;
          *)
            case "$parttype" in
              "$LINUXFS_TYPE"|"$LINUXSWAP_TYPE"|"$LINUXHOME_TYPE"|"$LINUXROOT_TYPE") PART_KIND[$name]=linux; os="Linux" ;;
              "$BASICDATA_TYPE") PART_KIND[$name]=data; os="data" ;;
              *) PART_KIND[$name]=other; os="${fstype:-unknown}" ;;
            esac ;;
        esac ;;
    esac
    rmdir "$m" 2>/dev/null || true
    # NIXBOOT/NIXOS: what this installer creates — leftovers of an earlier attempt.
    case "$label" in
      NIXBOOT|NIXOS|NIXCRYPT)
        if [ "${PART_KIND[$name]:-}" != esp-windows ]; then
          PART_KIND[$name]=linux; os="NixOS (earlier install attempt)"
        fi ;;
    esac
    PART_DESC[$name]="$(printf '%-16s %8s  %s%s' "$name" "$size" "$os" "${label:+  [$label]}")"
  done < <(lsblk -J -p -o NAME,TYPE,PARTTYPE,FSTYPE,SIZE,LABEL "$disk" | jq -r '
    .blockdevices[0].children // [] | .[] | select(.type == "part")
    | [.name, (.parttype // ""), (.fstype // ""), (.size // ""), (.label // "")] | join("\u001f")')
}

disk_summary() { # disk -> short "Windows + Fedora" text
  local disk=$1 p kinds=""
  for p in "${!PART_KIND[@]}"; do
    [[ $p == "$disk"* ]] || continue
    case ${PART_KIND[$p]} in
      windows|esp-windows) [[ $kinds == *Windows* ]] || kinds+="Windows " ;;
      linux) [[ $kinds == *Linux* ]] || kinds+="Linux " ;;
    esac
  done
  echo "${kinds:-no OS found}"
}

largest_free() { # disk -> "startMiB endMiB sizeMiB" of the biggest free gap
  { parted -m -s "$1" unit MiB print free 2>/dev/null || true; } | awk -F: '
    $5 == "free;" || $5 == "free" {
      s = $2; e = $3; sub(/MiB/, "", s); sub(/MiB/, "", e)
      s = int(s) + 1; e = int(e) - 1
      if (e - s > best) { best = e - s; bs = s; be = e }
    }
    END { if (best > 0) print bs, be, best; else print "0 0 0" }'
}

declare -A SCANNED=()
choose_disk() {
  local live d entries=() model size choice current=""
  live=$(live_disk || true)
  while read -r d; do
    [ "$d" = "$live" ] && continue
    if [ -z "${SCANNED[$d]:-}" ]; then
      gum spin --title "Looking at $d..." -- sleep 0.1
      scan_disk "$d"
      SCANNED[$d]=1
    fi
    size=$(lsblk -dnbo SIZE "$d"); model=$(lsblk -dno MODEL "$d" | sed 's/ *$//')
    local entry
    entry="$(printf '%-14s %10s  %-28s %s' "$d" "$(gib "$size")" "${model:0:28}" "$(disk_summary "$d")")"
    entries+=("$entry")
    [ "$d" = "${DISK:-}" ] && current=$entry
  done < <(lsblk -dnpo NAME,TYPE | awk '$2 == "disk" && $1 !~ /zram|loop|sr[0-9]/ { print $1 }')
  [ ${#entries[@]} -gt 0 ] || die "No disks found."
  clear_step 1 "Install on which disk?"
  choice=$(gum choose --header "Disk" ${current:+--selected "$current"} "${entries[@]}" "$BACK") || return 1
  [ "$choice" = "$BACK" ] && return 1
  DISK=${choice%% *}
  return 0
}

# ── installation plan ────────────────────────────────────────────────────────
MODE="" REMOVE=() CLEAN_EFI_DIRS=()
choose_mode() {
  local free opts=() choice p linux=() keep_windows=false current=""
  read -r _ _ free < <(largest_free "$DISK")
  for p in $(parts "$DISK"); do
    case ${PART_KIND[$p]:-} in
      linux) linux+=("$p") ;;
      windows|esp-windows) keep_windows=true ;;
    esac
  done
  opts+=("erase     Erase the whole disk")
  if [ "$free" -ge $(( MIN_ROOT_GIB * 1024 + ESP_MIB )) ]; then
    opts+=("free      Use the free space ($((free / 1024)) GiB), keep everything else")
  fi
  if [ ${#linux[@]} -gt 0 ]; then
    if $keep_windows; then
      opts+=("replace   Replace the old Linux, keep Windows")
    else
      opts+=("replace   Replace partitions I choose, keep the rest")
    fi
  fi
  for p in "${opts[@]}"; do [ "${p%% *}" = "$MODE" ] && current=$p; done

  while true; do
    clear_step 2 "How should $DISK be used?"
    box "$(echo "$DISK — current layout"; for p in $(parts "$DISK"); do echo "  ${PART_DESC[$p]:-$p}"; done)"
    if $keep_windows; then info "Windows is on this disk. 'erase' would delete it."; fi
    choice=$(gum choose --header "Mode" ${current:+--selected "$current"} "${opts[@]}" "$BACK") || return 1
    [ "$choice" = "$BACK" ] && return 1
    MODE=${choice%% *}
    REMOVE=() CLEAN_EFI_DIRS=()
    [ "$MODE" = replace ] || return 0

    local items=() sel=() picked
    for p in $(parts "$DISK"); do
      case ${PART_KIND[$p]:-} in
        windows|esp-windows) continue ;;   # never offered
      esac
      items+=("${PART_DESC[$p]}")
      if [ "${PART_KIND[$p]:-}" = linux ]; then sel+=("${PART_DESC[$p]}"); fi
    done
    title "Which partitions should go?"
    info "Windows and its EFI partition are not listed and stay untouched. Space selects, Enter confirms, Esc goes back."
    picked=$(gum choose --no-limit --header "Delete" \
      --selected "$(IFS=,; echo "${sel[*]:-}")" "${items[@]}") || continue
    if [ -z "$picked" ]; then warn "Nothing selected."; sleep 1; continue; fi
    while read -r p; do REMOVE+=("${p%% *}"); done <<<"$picked"

    # Old boot loaders of the removed Linux on the shared Windows ESP.
    for p in $(parts "$DISK"); do
      [ "${PART_KIND[$p]:-}" = esp-windows ] || continue
      local m d dirs=() presel=()
      m=$(mktemp -d)
      if mount -o ro "$p" "$m" 2>/dev/null; then
        while read -r d; do
          # Windows' own and the firmware vendor's folders are never offered.
          case ${d,,} in
            microsoft|boot|dell|hp|hpsa|lenovo|asus|acer|msi|gigabyte|toshiba|fujitsu|samsung|intel|amd|tools|memtest86) continue ;;
          esac
          dirs+=("$p:$d")
          # Pre-select only what looks like a Linux boot loader.
          case ${d,,} in
            arch|archlinux|grub|systemd|refind|fedora|ubuntu|debian|opensuse*|manjaro|endeavouros|cachyos|pop|mint|linuxmint|gentoo|void|nixos|limine|bazzite|centos|rocky|almalinux|linux)
              presel+=("$p:$d") ;;
          esac
        done < <(find "$m" -mindepth 2 -maxdepth 2 -ipath '*/efi/*' -type d -printf '%f\n')
        umount "$m"
      fi
      rmdir "$m"
      if [ ${#dirs[@]} -gt 0 ]; then
        title "Old boot loaders on the Windows EFI partition"
        info "Delete the ones of the Linux you're replacing (their firmware boot entries go too)."
        picked=$(gum choose --no-limit --header "Delete from $p (space toggles)" \
          --selected "$(IFS=,; echo "${presel[*]:-}")" "${dirs[@]}") || picked=""
        if [ -n "$picked" ]; then
          while read -r d; do CLEAN_EFI_DIRS+=("$d"); done <<<"$picked"
        fi
      fi
    done
    return 0
  done
}

choose_encryption() {
  local yes="Yes  LUKS2 — TPM2 unlock can be added once Secure Boot is on" no="No" choice current=""
  case ${ENCRYPT:-} in true) current=$yes ;; false) current=$no ;; esac
  while true; do
    clear_step 3 "Encrypt the system?"
    choice=$(gum choose --header "Encryption" ${current:+--selected "$current"} "$yes" "$no" "$BACK") || return 1
    case $choice in
      "$BACK") return 1 ;;
      "$no") ENCRYPT=false; LUKS_PASS=""; return 0 ;;
      *)
        if [ "${ENCRYPT:-}" = true ] && [ -n "${LUKS_PASS:-}" ] &&
           gum confirm "Keep the passphrase you already typed?"; then
          return 0
        fi
        if LUKS_PASS=$(ask_password "Disk encryption passphrase (keep it — it's the fallback when the TPM says no)"); then
          ENCRYPT=true
          return 0
        fi ;;   # Esc in the password prompt: ask again
    esac
  done
}

choose_accounts() {
  clear_step 4 "Accounts"
  if [ ! -f "$ACCOUNTS" ] && [ -f "$REPO/hosts/$PRESET/accounts.json" ]; then
    cp "$REPO/hosts/$PRESET/accounts.json" "$ACCOUNTS"
  fi
  local rc=0
  NEXO_FLAKE="$REPO" bash "$REPO/core/tools/nexo-accounts.sh" \
    --file "$ACCOUNTS" --passwords "$PASSWORDS" --host "$PRESET" || rc=$?
  [ "$rc" = 0 ] || return 1          # 10 = ← Back; anything else: back too
  [ -s "$PASSWORDS" ] || return 1
  return 0
}

choose_secureboot() {
  local sb now="Enroll now — create this machine's keys and enroll them (with Microsoft's)"
  local later="Later — sign with our keys now, enroll with 'nexo-secureboot enroll'" choice current
  sb=$(sbctl status --json 2>/dev/null || true)
  [ -n "$sb" ] || sb='{}'
  SB_SETUP=$(jq -r '.setup_mode // false' <<<"$sb" 2>/dev/null || echo false)
  SB_ON=$(jq -r '.secure_boot // false' <<<"$sb" 2>/dev/null || echo false)
  clear_step 5 "Secure Boot"
  if [ "$SB_SETUP" = true ]; then
    info "The firmware is in Setup Mode, so keys can be enrolled right now."
    current=$($ENROLL && echo "$now" || echo "$later")
    choice=$(gum choose --header "Secure Boot keys" --selected "$current" "$now" "$later" "$BACK") || return 1
    case $choice in
      "$BACK") return 1 ;;
      "$now") ENROLL=true ;;
      *) ENROLL=false ;;
    esac
  else
    ENROLL=false
    info "Keys for this machine will be created and Limine signed with them."
    info "To enforce them later: firmware → Setup Mode, then run 'nexo-secureboot enroll'."
    if [ "$SB_ON" = true ]; then
      warn "Secure Boot is ON right now with other keys: the new system won't boot until you enroll its keys or turn Secure Boot off."
    fi
    choice=$(gum choose --header "Secure Boot" "OK" "$BACK") || return 1
    [ "$choice" = "$BACK" ] && return 1
  fi
  return 0
}

plan_box() {
  local lines=() p
  lines+=("$(gum style --bold --foreground '#89b4fa' 'Ready to install')" "")
  lines+=("Machine     $PRESET")
  lines+=("Disk        $DISK  ($(gib "$(lsblk -dnbo SIZE "$DISK")"))")
  case $MODE in
    erase) lines+=("Disk usage  $(gum style --foreground '#f38ba8' 'ERASE EVERYTHING on the disk')") ;;
    free) lines+=("Disk usage  use free space, nothing deleted") ;;
    replace)
      lines+=("Disk usage  replace — delete:")
      for p in "${REMOVE[@]}"; do lines+=("              $(gum style --foreground '#f38ba8' "${PART_DESC[$p]:-$p}")"); done
      for p in "${CLEAN_EFI_DIRS[@]}"; do lines+=("              $(gum style --foreground '#f9e2af' "EFI/${p#*:} on ${p%%:*}")"); done ;;
  esac
  lines+=("Layout      ${ESP_MIB} MiB EFI (Limine) + Btrfs @ @home @nix @log, zram swap")
  lines+=("Encryption  $($ENCRYPT && echo 'LUKS2 (argon2id)' || echo 'none')")
  lines+=("Accounts    $(jq -r '.main as $m | [.users | to_entries[] | .key + (if .key == $m then " (main)" elif .value.admin then " (admin)" else "" end)] | join(", ")' "$ACCOUNTS")")
  lines+=("SecureBoot  own keys$($ENROLL && echo ', enrolled now' || echo ', enroll later')")
  box "${lines[@]}"
}

# The summary is a hub: install, or jump to any setting and come back here.
review() {
  local choice typed
  while true; do
    clear
    plan_box
    choice=$(gum choose --header "Install, or change something" \
      "✔ Install now" \
      "  Change machine ($PRESET)" \
      "  Change disk ($DISK)" \
      "  Change disk usage ($MODE)" \
      "  Change encryption" \
      "  Change accounts" \
      "  Change Secure Boot" \
      "✘ Quit") || continue
    case $choice in
      "✔ Install now")
        if [ "$MODE" = erase ]; then
          typed=$(gum input --header "Type ERASE to wipe $DISK (Esc goes back)" --placeholder ERASE) || continue
          [ "$typed" = ERASE ] || { warn "Not wiped — you typed '$typed'."; sleep 1.5; continue; }
        else
          gum confirm --default=false "Write the changes to $DISK?" || continue
        fi
        return 0 ;;
      *"Change machine"*) run_steps choose_preset || true ;;
      *"Change disk usage"*) run_steps choose_mode || true ;;
      *"Change disk "*) run_steps choose_disk choose_mode || true ;;
      *"Change encryption"*) run_steps choose_encryption || true ;;
      *"Change accounts"*) run_steps choose_accounts || true ;;
      *"Change Secure Boot"*) run_steps choose_secureboot || true ;;
      "✘ Quit") gum confirm --default=false "Quit without installing?" && exit 0 ;;
    esac
  done
}

# ── disk work ────────────────────────────────────────────────────────────────
release_disk() {
  local p
  swapoff -a 2>/dev/null || true
  umount -R "$MNT" 2>/dev/null || true
  cryptsetup close "$CRYPT_NAME" 2>/dev/null || true
  for p in $(lsblk -rnpo NAME "$DISK" | tac); do   # children (mappers) first
    umount "$p" 2>/dev/null || true
    [[ $p == /dev/mapper/* ]] && cryptsetup close "$p" 2>/dev/null || true
  done
}

partnum() { cat "/sys/class/block/$(basename "$1")/partition"; }

new_partition() { # name fstype start end -> prints the new partition's device
  local before after
  before=$(parts "$DISK" | sort)
  parted -s -a optimal "$DISK" unit MiB mkpart "$1" "$2" "$3" "$4" >&2
  settle "$DISK"
  after=$(parts "$DISK" | sort)
  comm -13 <(echo "$before") <(echo "$after") | head -n1
}

clean_efi_dirs() {
  local item part dir m num
  for item in "${CLEAN_EFI_DIRS[@]}"; do
    part=${item%%:*}; dir=${item#*:}
    m=$(mktemp -d)
    mount -t vfat "$part" "$m"
    rm -rf "$m/EFI/$dir" "$m/efi/$dir" 2>/dev/null || true
    find "$m" -mindepth 2 -maxdepth 2 -ipath "*/efi/$dir" -type d -exec rm -rf {} +
    umount "$m"; rmdir "$m"
    # Firmware entries that pointed into that folder.
    while read -r num; do
      efibootmgr -q -b "$num" -B || true
    done < <(efibootmgr 2>/dev/null | grep -i "\\\\EFI\\\\$dir\\\\" | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\).*/\1/p')
  done
}

partition_disk() {
  release_disk
  case $MODE in
    erase)
      wipefs -af "$DISK"
      sgdisk --zap-all "$DISK"
      parted -s "$DISK" mklabel gpt
      settle "$DISK" ;;
    replace)
      local p
      for p in "${REMOVE[@]}"; do
        wipefs -af "$p" || true
        parted -s "$DISK" rm "$(partnum "$p")"
      done
      settle "$DISK"
      clean_efi_dirs ;;
  esac
  local s e size
  read -r s e size < <(largest_free "$DISK")
  [ "$size" -ge $(( MIN_ROOT_GIB * 1024 + ESP_MIB )) ] ||
    die "Largest free area on $DISK is only $((size / 1024)) GiB (need $MIN_ROOT_GIB+). Shrink Windows in Disk Management first."
  ESP_PART=$(new_partition NIXBOOT fat32 "$s" "$((s + ESP_MIB))")
  parted -s "$DISK" set "$(partnum "$ESP_PART")" esp on
  ROOT_PART=$(new_partition NIXOS btrfs "$((s + ESP_MIB))" "$e")
  settle "$DISK"
  [ -b "$ESP_PART" ] && [ -b "$ROOT_PART" ] || die "Could not find the new partitions."
  keep ESP_PART ROOT_PART
}

format_and_mount() {
  # Old signatures (the replaced Linux's ext4, ...) can confuse type
  # detection; wipe them, and always mount with an explicit type.
  wipefs -af "$ESP_PART" "$ROOT_PART"
  modprobe btrfs 2>/dev/null || true
  modprobe vfat 2>/dev/null || true
  mkfs.fat -F 32 -n NIXBOOT "$ESP_PART"
  local dev=$ROOT_PART
  if $ENCRYPT; then
    printf '%s' "$LUKS_PASS" | cryptsetup luksFormat --type luks2 --batch-mode \
      --label NIXCRYPT --key-file=- "$ROOT_PART"
    printf '%s' "$LUKS_PASS" | cryptsetup open --allow-discards --key-file=- "$ROOT_PART" "$CRYPT_NAME"
    dev=/dev/mapper/$CRYPT_NAME
  fi
  mkfs.btrfs -f -L NIXOS "$dev"
  udevadm settle 2>/dev/null || sleep 2
  mkdir -p "$MNT"
  mount -t btrfs "$dev" "$MNT"
  local sv
  for sv in @ @home @nix @log; do btrfs subvolume create "$MNT/$sv"; done
  umount "$MNT"
  local o=compress=zstd:1,noatime
  mount -t btrfs -o "subvol=@,$o" "$dev" "$MNT"
  mkdir -p "$MNT"/{home,nix,var/log,boot}
  mount -t btrfs -o "subvol=@home,$o" "$dev" "$MNT/home"
  mount -t btrfs -o "subvol=@nix,$o" "$dev" "$MNT/nix"
  mount -t btrfs -o "subvol=@log,$o" "$dev" "$MNT/var/log"
  mount -t vfat -o umask=0077 "$ESP_PART" "$MNT/boot"
  ROOT_FS_DEV=$dev
  keep ROOT_FS_DEV
}

write_host_files() { # target repo
  local t=$1 hd="$1/hosts/$PRESET" fs_uuid esp_uuid luks_uuid release
  fs_uuid=$(blkid -s UUID -o value "$ROOT_FS_DEV")
  esp_uuid=$(blkid -s UUID -o value "$ESP_PART")
  release=$(nix --extra-experimental-features "nix-command flakes" eval --raw \
    "path:$t#nixosConfigurations.$PRESET.config.system.nixos.release" 2>>"$LOG" || nixos-version | cut -d. -f1-2)

  nixos-generate-config --root "$MNT" --no-filesystems --show-hardware-config > "$hd/hardware-configuration.nix"

  {
    echo "# Written by install.sh on $(date +%F) for $DISK. Disks of this installation."
    echo "{"
    local sv mp
    for sv in "@:/" "@home:/home" "@nix:/nix" "@log:/var/log"; do
      mp=${sv#*:}
      echo "  fileSystems.\"$mp\" = {"
      echo "    device = \"/dev/disk/by-uuid/$fs_uuid\";"
      echo "    fsType = \"btrfs\";"
      echo "    options = [ \"subvol=${sv%%:*}\" \"compress=zstd:1\" \"noatime\" ];"
      [ "$mp" = /var/log ] && echo "    neededForBoot = true;"
      echo "  };"
    done
    echo "  fileSystems.\"/boot\" = {"
    echo "    device = \"/dev/disk/by-uuid/$esp_uuid\";"
    echo "    fsType = \"vfat\";"
    echo "    options = [ \"fmask=0077\" \"dmask=0077\" ];"
    echo "  };"
    if $ENCRYPT; then
      luks_uuid=$(blkid -s UUID -o value "$ROOT_PART")
      echo
      echo "  # TPM2 unlock once enrolled (nexo-secureboot tpm); passphrase otherwise."
      echo "  boot.initrd.luks.devices.$CRYPT_NAME = {"
      echo "    device = \"/dev/disk/by-uuid/$luks_uuid\";"
      echo "    allowDiscards = true;"
      echo "    bypassWorkqueues = true;"
      echo "    crypttabExtraOpts = [ \"tpm2-device=auto\" ];"
      echo "  };"
    fi
    echo
    echo "  system.stateVersion = \"$release\";"
    echo "}"
  } > "$hd/install.nix"
}

check_config() { # target repo
  [ -n "$PRESET" ] && [ -f "$1/flake.nix" ] && [ -f "$1/hosts/$PRESET/default.nix" ] ||
    die "The configuration in $1 is incomplete (preset '$PRESET')."
}

install_job() { # target repo — runs in the background behind the live screen
  # Same store and substituters as nixos-install uses, so the totals match.
  dry_run --store "$MNT" --extra-substituters 'auto?trusted=1' \
    "path:$1#nixosConfigurations.$PRESET.config.system.build.toplevel"
  nixos-install --root "$MNT" --flake "path:$1#$PRESET" --no-root-passwd --no-channel-copy
}

copy_repo() { # dest
  mkdir -p "$1"
  # Everything except build results; keeps .git so the history comes along.
  tar -C "$REPO" --exclude='./result' --exclude='./result-*' -cf - . | tar -C "$1" -xf -
  # From `nix run` the source is the read-only Nix store; make the copy editable.
  chmod -R u+w "$1"
}

git_track() { # repo
  local g=(git -c safe.directory='*' -C "$1")
  if [ -d "$1/.git" ]; then "${g[@]}" add -A; else
    "${g[@]}" init -q && "${g[@]}" add -A
  fi
}

setup_secureboot() {
  if [ ! -d /var/lib/sbctl/keys ]; then
    sbctl create-keys
  fi
  if $ENROLL; then
    sbctl enroll-keys --microsoft --firmware-builtin
  fi
  mkdir -p "$MNT/var/lib"
  cp -a /var/lib/sbctl "$MNT/var/lib/"
}

give_config() { # /etc/nixos belongs to the main account: nexo-update uses its git/GitHub login
  local main
  main=$(jq -r '.main // "nexoniarz"' "$ACCOUNTS")
  nixos-enter --root "$MNT" -- chown -R "$main:users" /etc/nixos
}

set_passwords() {
  nixos-enter --root "$MNT" -- chpasswd < "$PASSWORDS"
  shred -u "$PASSWORDS" 2>/dev/null || rm -f "$PASSWORDS"
}

do_install() {
  local target="$MNT/etc/nixos"
  echo "── $(date '+%F %T') installing $PRESET on $DISK ($MODE)" >> "$LOG"; : > "$STATE"
  title "Installing"
  step "Partitioning $DISK" partition_disk
  step "Formatting ($($ENCRYPT && echo 'LUKS2 + ')Btrfs) and mounting" format_and_mount
  step "Copying the configuration to /etc/nixos" copy_repo "$target"
  step "Writing hardware-configuration.nix and install.nix" write_host_files "$target"
  step "Writing accounts.json" cp "$ACCOUNTS" "$target/hosts/$PRESET/accounts.json"
  step "Looking for other operating systems" \
    bash "$REPO/core/tools/nexo-detect-os.sh" --output "$target/hosts/$PRESET/other-systems.json" --own-esp "$ESP_PART"
  info "$(jq -r 'if length == 0 then "  none found" else .[] | "  • \(.name)" end' "$target/hosts/$PRESET/other-systems.json")"
  step "Registering files with git" git_track "$target"
  step "Secure Boot keys" setup_secureboot
  step "Checking the configuration" check_config "$target"
  info "  Planning and building can take a while — press G to play while you wait."
  fun_build "Installing $PRESET" install_job "$target"
  step "Setting account passwords" set_passwords
  step "Giving /etc/nixos to the main account" give_config
  step "Final git registration" git_track "$target"

  local next=("$(gum style --bold --foreground '#a6e3a1' '✔ Installed.')" "")
  next+=("Remove the USB stick and reboot. Limine is first in the boot order.")
  if $ENROLL; then
    next+=("" "Keys are enrolled: turn Secure Boot ON in the UEFI setup.")
  else
    next+=("" "Secure Boot, after the first boot:"
      "  nexo-secureboot firmware   (clear keys = Setup Mode)"
      "  nexo-secureboot enroll     then turn Secure Boot ON")
  fi
  $ENCRYPT && next+=("" "With Secure Boot on, let the TPM unlock the disk:  nexo-secureboot tpm")
  next+=("" "Add or change accounts any time:  nexo-accounts")
  next+=("" "Keep it up to date:  nexo-update")
  next+=("" "Rebuild later with:  nexo-rebuild   (or: sudo nixos-rebuild switch --flake /etc/nixos)")
  box "${next[@]}"
}

# ── adopt: switch an existing NixOS install over to this config ──────────────
adopt_job() { # target repo
  dry_run "$1#nixosConfigurations.$PRESET.config.system.build.toplevel"
  nixos-rebuild boot --flake "$1#$PRESET" --install-bootloader
}

do_adopt() {
  choose_preset
  local target=/etc/nixos backup="" old_hw old_sv
  [ "$(hostname)" != "$PRESET" ] && warn "This machine is called $(hostname); it will become $PRESET."
  findmnt -no FSTYPE /boot | grep -q vfat || die "/boot is not the EFI partition (vfat). Limine needs it there."
  local free_mib
  free_mib=$(df -m --output=avail /boot | tail -n1 | tr -d ' ')
  [ "$free_mib" -ge 300 ] || warn "Only ${free_mib} MiB free on /boot."

  old_hw=/etc/nixos/hardware-configuration.nix
  old_sv=$(grep -rhoE 'system\.stateVersion *= *"[0-9.]+"' /etc/nixos/*.nix 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+' || true)

  box "Adopt this machine as $(gum style --bold "$PRESET")" "" \
    "• /etc/nixos is moved to /etc/nixos.bak-<date> and this repo copied in" \
    "• hardware-configuration.nix is taken over from the current system" \
    "• system.stateVersion stays ${old_sv:-as the preset says}" \
    "• Limine replaces the current boot loader (old firmware entries stay)" \
    "• Secure Boot keys are created; enroll later with nexo-secureboot enroll" \
    "• nixos-rebuild boot: the new setup starts after the next reboot"
  gum confirm "Go ahead?" || die "Cancelled."
  : > "$LOG"; : > "$STATE"

  if [ "$(readlink -f "$REPO")" != "$(readlink -f "$target")" ]; then
    if [ -e "$target" ]; then
      backup="/etc/nixos.bak-$(date +%Y%m%d-%H%M%S)"
      step "Backing up /etc/nixos to $backup" mv "$target" "$backup"
      old_hw="$backup/hardware-configuration.nix"
    fi
    step "Copying the configuration to /etc/nixos" copy_repo "$target"
  fi
  if [ -f "$old_hw" ]; then
    step "Taking over hardware-configuration.nix" cp "$old_hw" "$target/hosts/$PRESET/hardware-configuration.nix"
  elif [ ! -f "$target/hosts/$PRESET/hardware-configuration.nix" ]; then
    step "Generating hardware-configuration.nix" bash -c \
      "nixos-generate-config --show-hardware-config > '$target/hosts/$PRESET/hardware-configuration.nix'"
  fi
  if [ -n "$old_sv" ]; then
    printf '# Written by install.sh (adopt) on %s.\n{\n  system.stateVersion = "%s";\n}\n' \
      "$(date +%F)" "$old_sv" > "$target/hosts/$PRESET/install.nix"
  fi
  step "Looking for other operating systems" \
    bash "$REPO/core/tools/nexo-detect-os.sh" --output "$target/hosts/$PRESET/other-systems.json"
  step "Registering files with git" git_track "$target"
  if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    step "Giving /etc/nixos to $SUDO_USER" chown -R "$SUDO_USER:$(id -gn "$SUDO_USER")" "$target"
  fi
  fun_build "Building $PRESET and installing Limine" adopt_job "$target"

  box "$(gum style --bold --foreground '#a6e3a1' '✔ Done.')" "" \
    "Reboot: the firmware starts Limine now." \
    "${backup:+Old config: $backup}" \
    "Secure Boot:  nexo-secureboot firmware → Setup Mode → nexo-secureboot enroll → Secure Boot ON" \
    "Then (encrypted disks only):  nexo-secureboot tpm"
}

# ── main ─────────────────────────────────────────────────────────────────────
[ -d /sys/firmware/efi ] || { echo "Boot the machine in UEFI mode (not legacy/CSM)." >&2; exit 1; }

is_live() {
  grep -qi 'VARIANT_ID=.*installer' /etc/os-release 2>/dev/null ||
    [ "$(findmnt -no FSTYPE /)" = tmpfs ] || [ -d /iso ]
}

banner
if is_live; then
  ACTION=install
else
  title "This is an installed system."
  ACTION=$(gum choose --header "What do you want to do?" \
    "adopt     Switch this NixOS to the nexo config (keeps disks and data)" \
    "install   Install onto another disk (from a live USB is safer)") || exit 1
  ACTION=${ACTION%% *}
fi

case $ACTION in
  adopt) do_adopt ;;
  install)
    rm -f "$ACCOUNTS" "$PASSWORDS"
    PRESET="" DISK="" ENCRYPT="" LUKS_PASS="" ENROLL=false
    until run_steps choose_preset choose_disk choose_mode choose_encryption choose_accounts choose_secureboot; do
      gum confirm --default=false "Quit the installer?" && exit 0
    done
    review
    do_install ;;
esac
