# nexo-detect-os — find other operating systems on every disk and write the
# Limine menu entries for them (hosts/<host>/other-systems.json).
#
#   nexo-detect-os                 write /etc/nixos/hosts/$(hostname)/other-systems.json
#   nexo-detect-os --print         only show what was found
#   nexo-detect-os --output FILE   write somewhere else (the installer uses this)
#   nexo-detect-os --own-esp DEV   the ESP this NixOS boots from (default: /boot's)
set -euo pipefail

ESP_TYPE=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
flake=${NEXO_FLAKE:-/etc/nixos}
output="$flake/hosts/$(hostname)/other-systems.json"
own_esp=""
print_only=false

while [ $# -gt 0 ]; do
  case $1 in
    --print) print_only=true ;;
    --output) output=$2; shift ;;
    --own-esp) own_esp=$2; shift ;;
    -h|--help) echo "usage: nexo-detect-os [--print] [--output FILE] [--own-esp DEV]"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ "$(id -u)" != 0 ]; then
  exec sudo --preserve-env=NEXO_FLAKE "$0" "$@"
fi

if [ -z "$own_esp" ]; then
  own_esp=$(findmnt -no SOURCE /boot 2>/dev/null || true)
fi
[ -n "$own_esp" ] && own_esp=$(readlink -f "$own_esp")

# Directories under EFI/ that are never another OS.
skip_dirs=" boot limine nixos nixos-grub signed-grub linux tools dell hp lenovo asus msi gigabyte acer memtest86 hpsa "

pretty_name() {
  case ${1,,} in
    fedora) echo "Fedora" ;;
    ubuntu) echo "Ubuntu" ;;
    debian) echo "Debian" ;;
    opensuse*|suse) echo "openSUSE" ;;
    arch|archlinux) echo "Arch Linux" ;;
    cachyos) echo "CachyOS" ;;
    endeavouros) echo "EndeavourOS" ;;
    manjaro) echo "Manjaro" ;;
    pop|popos|pop_os) echo "Pop!_OS" ;;
    mint|linuxmint) echo "Linux Mint" ;;
    bazzite) echo "Bazzite" ;;
    centos) echo "CentOS" ;;
    rocky) echo "Rocky Linux" ;;
    almalinux) echo "AlmaLinux" ;;
    gentoo) echo "Gentoo" ;;
    void) echo "Void Linux" ;;
    systemd) echo "systemd-boot" ;;
    refind) echo "rEFInd" ;;
    *) echo "${1^}" ;;
  esac
}

work=$(mktemp -d)
cleanup() {
  for m in "$work"/mnt-*; do
    [ -d "$m" ] && { umount "$m" 2>/dev/null || true; rmdir "$m" 2>/dev/null || true; }
  done
  rm -rf "$work"
}
trap cleanup EXIT

entries="[]"
add_entry() { # name partuuid path
  entries=$(jq -c --arg n "$1" --arg u "$2" --arg p "$3" \
    '. + [{name: $n, partuuid: $u, path: $p}]' <<<"$entries")
}

n=0
while IFS=$'\x1f' read -r dev partuuid mnt; do
  [ -n "$partuuid" ] || continue
  n=$((n + 1))
  root=$mnt
  if [ -z "$root" ]; then
    root="$work/mnt-$n"
    mkdir -p "$root"
    if ! mount -t vfat -o ro "$dev" "$root" 2>/dev/null; then
      rmdir "$root"; continue
    fi
  fi
  efi=$(find "$root" -mindepth 1 -maxdepth 1 -type d -iname efi | head -n1)
  [ -n "$efi" ] || continue

  is_own=false
  [ "$(readlink -f "$dev")" = "$own_esp" ] && is_own=true

  # Windows Boot Manager
  bootmgfw=$(find "$efi" -maxdepth 3 -ipath "*/microsoft/boot/bootmgfw.efi" -type f | head -n1)
  if [ -n "$bootmgfw" ]; then
    add_entry "Windows" "$partuuid" "/${bootmgfw#"$root"/}"
  fi

  # Other Linux distributions / boot managers (not on our own ESP, where old
  # leftovers of previous NixOS boot setups live).
  $is_own && continue
  while IFS= read -r dir; do
    base=$(basename "$dir")
    case "$skip_dirs" in *" ${base,,} "*) continue ;; esac
    [ "${base,,}" = microsoft ] && continue
    loader=""
    for candidate in shimx64.efi grubx64.efi systemd-bootx64.efi refind_x64.efi; do
      loader=$(find "$dir" -maxdepth 1 -type f -iname "$candidate" | head -n1)
      [ -n "$loader" ] && break
    done
    [ -n "$loader" ] || continue
    add_entry "$(pretty_name "$base")" "$partuuid" "/${loader#"$root"/}"
  done < <(find "$efi" -mindepth 1 -maxdepth 1 -type d | sort)
done < <(lsblk -J -p -o NAME,PARTTYPE,PARTUUID,MOUNTPOINT |
  jq -r --arg t "$ESP_TYPE" '.. | objects | select(.parttype? == $t)
    | [.name, (.partuuid // ""), (.mountpoint // "")] | join("\u001f")')

# Same name twice (two Windows installs...): add a short partition id.
entries=$(jq -c '
  group_by(.name) | map(if length > 1
    then map(.name += " (" + (.partuuid | .[0:8]) + ")") else . end) | add // []
  | sort_by(if (.name | startswith("Windows")) then 0 else 1 end, .name)' <<<"$entries")

count=$(jq length <<<"$entries")
if [ "$count" = 0 ]; then
  echo "No other operating systems found."
else
  echo "Found $count other system(s):"
  jq -r '.[] | "  • \(.name)  —  guid(\(.partuuid)):\(.path)"' <<<"$entries"
fi

$print_only && exit 0

mkdir -p "$(dirname "$output")"
new=$(jq . <<<"$entries")
if [ -f "$output" ] && [ "$(cat "$output")" = "$new" ]; then
  echo "$output is up to date."
  exit 0
fi
printf '%s\n' "$new" > "$output"
echo "Wrote $output"
# Flakes only see files git knows about.
git() { command git -c safe.directory='*' "$@"; }
repo=$(git -C "$(dirname "$output")" rev-parse --show-toplevel 2>/dev/null || true)
if [ -n "$repo" ]; then
  git -C "$repo" add -- "$output" && echo "Added it to git in $repo. Rebuild to update the Limine menu."
fi
