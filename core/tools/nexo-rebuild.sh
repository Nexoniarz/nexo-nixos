# nexo-rebuild — refresh the other-OS boot entries, then nixos-rebuild this
# machine from /etc/nixos.   nexo-rebuild [switch|boot|test|build|dry-build] [args...]
set -euo pipefail
if [ "$(id -u)" != 0 ]; then
  exec sudo "$0" "$@"
fi
flake=${NEXO_FLAKE:-/etc/nixos}
action=${1:-switch}
[ $# -gt 0 ] && shift
host=$(hostname)
[ -d "$flake/hosts/$host" ] || { echo "No preset hosts/$host in $flake" >&2; exit 1; }
NEXO_FLAKE=$flake nexo-detect-os || echo "(OS detection failed; keeping the previous boot entries)" >&2
exec nixos-rebuild "$action" --flake "$flake#$host" "$@"
