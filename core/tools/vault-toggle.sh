# Mount only the intended encrypted volume; never initialize silently.
set -euo pipefail
umask 077
usage() { echo 'Usage: vault-toggle [--init]'; }
case "${1:-}" in ""|--init) ;; -h|--help) usage; exit 0 ;; *) usage >&2; exit 2 ;; esac
[[ $# -le 1 ]] || { usage >&2; exit 2; }
[[ $EUID -ne 0 ]] || { echo 'Run as your desktop user, not root.' >&2; exit 1; }
volume="${VAULT_VOLUME:-/run/media/${SUDO_USER:-$USER}/Lukas}"
cipher="$volume/.vault_cipher"
mount_dir="$HOME/Vault"
lock_dir="${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR must be set}"
exec 9>"$lock_dir/vault-toggle.lock"
flock -n 9 || { echo 'Another vault operation is running.' >&2; exit 1; }
[[ ! -L "$mount_dir" && ! -L "$cipher" ]] || { echo 'Refusing symbolic-link vault paths.' >&2; exit 1; }
if mountpoint -q "$mount_dir"; then
  [[ ${1:-} != --init ]] || { echo 'Vault is already mounted.' >&2; exit 1; }
  [[ $(findmnt -n -o FSTYPE --mountpoint "$mount_dir") == fuse.gocryptfs ]] || { echo 'Unexpected filesystem mounted at Vault.' >&2; exit 1; }
  sync -f "$mount_dir"
  if command -v fusermount >/dev/null; then fusermount -u "$mount_dir"; else fusermount3 -u "$mount_dir"; fi
  echo 'Vault unmounted.'
  exit 0
fi
[[ ! -L "$volume" ]] && mountpoint -q "$volume" || { echo "Mount the vault drive first: $volume" >&2; exit 1; }
mkdir -p -m 700 "$mount_dir"
[[ -z $(find "$mount_dir" -mindepth 1 -maxdepth 1 -print -quit) ]] || { echo 'Vault mount directory is not empty.' >&2; exit 1; }
if [[ ! -f "$cipher/gocryptfs.conf" ]]; then
  [[ ${1:-} == --init ]] || { echo 'Vault is not initialized. Run vault-toggle --init intentionally.' >&2; exit 1; }
  mkdir -p -m 700 "$cipher"
  gocryptfs -init "$cipher" 9>&-
fi
# Do not expose decrypted content to other local users.
gocryptfs "$cipher" "$mount_dir" 9>&-
echo "Vault mounted at $mount_dir."
