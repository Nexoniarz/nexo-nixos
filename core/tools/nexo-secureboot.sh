# nexo-secureboot — own-key Secure Boot and TPM2 disk unlock.
usage() {
  cat <<'EOF'
nexo-secureboot <command>

  status       Secure Boot, keys, TPM and LUKS unlock state
  enroll       enroll this machine's keys (firmware must be in Setup Mode),
               together with Microsoft's (Windows, GPU firmware) and the
               vendor's built-in keys, then re-sign Limine
  tpm [--pin]  let the TPM unlock the encrypted disk(s) when Secure Boot is
               on with our keys (PCR 7). --pin also asks for a PIN at boot.
  tpm-remove   remove TPM unlock again (passphrase only)
  firmware     reboot into the UEFI setup

Order on a new machine:
  1. nexo-secureboot firmware   -> enable "Setup Mode" / "Reset to setup mode"
                                   (clear keys; do NOT disable the TPM)
  2. nexo-secureboot enroll
  3. reboot, turn Secure Boot ON in the UEFI setup
  4. nexo-secureboot tpm        (only with an encrypted disk)
EOF
}
set -euo pipefail

if [ "$(id -u)" != 0 ]; then
  exec sudo "$0" "$@"
fi

c_ok=$'\e[32m' c_warn=$'\e[33m' c_err=$'\e[31m' c_dim=$'\e[2m' c_off=$'\e[0m'
ok()   { echo "${c_ok}✔${c_off} $*"; }
warn() { echo "${c_warn}!${c_off} $*"; }
die()  { echo "${c_err}✘${c_off} $*" >&2; exit 1; }

sb_json() { sbctl status --json 2>/dev/null || echo '{}'; }
sb_field() { jq -r ".$1 // false" <<<"$(sb_json)"; }

luks_devices() {
  lsblk -rpno NAME,FSTYPE | awk '$2 == "crypto_LUKS" { print $1 }'
}

cmd_status() {
  echo "── Secure Boot"
  sbctl status || true
  echo
  echo "── Boot chain"
  local v other
  v=$(sbctl verify 2>/dev/null || true)
  if grep -qiE 'limine/BOOTX64\.EFI is signed' <<<"$v"; then
    ok "Limine is signed with this machine's key"
  else
    warn "Limine is not signed — run: nexo-secureboot enroll  (or: sudo nixos-rebuild boot)"
  fi
  echo "  Kernels and initrds are not signed, and don't need to be: Limine checks their"
  echo "  BLAKE2 hashes against limine.conf, whose own hash is built into the signed Limine."
  other=$(grep -iv 'limine/BOOTX64\.EFI' <<<"$v" | grep -iv 'bzImage\|initrd' | grep -i 'not signed' || true)
  if [ -n "$other" ]; then
    echo "  Other unsigned EFI files (old boot loaders nothing starts anymore — can be deleted):"
    sed 's/^/    /' <<<"$other"
  fi
  echo
  echo "── TPM"
  if [ -e /dev/tpmrm0 ]; then ok "TPM 2.0 present"; else warn "no TPM 2.0 device"; fi
  echo
  echo "── Encrypted disks"
  local found=false
  while read -r dev; do
    [ -n "$dev" ] || continue
    found=true
    echo "  $dev"
    systemd-cryptenroll "$dev" 2>/dev/null | sed 's/^/    /' || true
  done < <(luks_devices)
  $found || echo "  ${c_dim}none${c_off}"
}

resign_bootloader() {
  echo "Re-installing and signing Limine..."
  /run/current-system/bin/switch-to-configuration boot
  sbctl verify || true
}

cmd_enroll() {
  if [ ! -d /var/lib/sbctl/keys ]; then
    echo "Creating this machine's Secure Boot keys..."
    sbctl create-keys
  fi
  if [ "$(sb_field setup_mode)" != true ]; then
    cat <<EOF
${c_warn}The firmware is not in Setup Mode${c_off}, so keys can't be enrolled yet.

In the UEFI setup (nexo-secureboot firmware), under Secure Boot:
  • ASUS:     Key Management → "Clear Secure Boot Keys" (or Delete All Secure Boot Variables)
  • Gigabyte: Secure Boot Mode → Custom → "Delete all Secure Boot Variables"
  • Dell:     Secure Boot → Expert Key Management → "Delete All Keys"  (or Custom Mode → Delete)
Leave Secure Boot itself OFF, save, boot back here and run: nexo-secureboot enroll
EOF
    exit 1
  fi
  # The kernel marks the Secure Boot variables immutable (chattr +i) so
  # nothing rewrites them by accident; sbctl refuses until that's lifted.
  # It comes back by itself at the next boot.
  local v
  for v in /sys/firmware/efi/efivars/{PK,KEK,db,dbx}-*; do
    [ -e "$v" ] && chattr -i "$v" 2>/dev/null || true
  done
  echo "Enrolling keys (own + Microsoft + firmware built-in)..."
  if ! sbctl enroll-keys --microsoft --firmware-builtin; then
    warn "That didn't work with the firmware's built-in keys; trying own + Microsoft only..."
    sbctl enroll-keys --microsoft || die "Enrolling failed. Is the firmware really in Setup Mode? (nexo-secureboot status)"
  fi
  ok "Keys enrolled."
  resign_bootloader
  echo
  ok "Done. Reboot, turn Secure Boot ON in the UEFI setup, then check: nexo-secureboot status"
  if [ -n "$(luks_devices)" ]; then
    echo "  Then let the TPM unlock the disk: nexo-secureboot tpm"
  fi
}

cmd_tpm() {
  local pin=no force=false
  for a in "$@"; do
    case $a in
      --pin) pin=yes ;;
      --force) force=true ;;
      *) die "unknown argument: $a" ;;
    esac
  done
  [ -e /dev/tpmrm0 ] || die "No TPM 2.0 device. Enable the TPM (fTPM / PTT / Security Chip) in the UEFI setup."
  if [ "$(sb_field secure_boot)" != true ] && ! $force; then
    die "Secure Boot is off. PCR 7 would be sealed to the insecure state and break once you turn it on.
  Enable Secure Boot first (nexo-secureboot enroll), or pass --force."
  fi
  local any=false
  while read -r dev; do
    [ -n "$dev" ] || continue
    any=true
    echo "── $dev  (type the current disk passphrase when asked)"
    systemd-cryptenroll "$dev" --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 --tpm2-with-pin="$pin"
  done < <(luks_devices)
  $any || die "No LUKS-encrypted partitions found."
  ok "TPM unlock enrolled. The passphrase still works as a fallback — keep it."
  echo "  If Secure Boot keys or settings change, the TPM refuses and you'll be asked for the passphrase;"
  echo "  run 'nexo-secureboot tpm' again afterwards."
}

cmd_tpm_remove() {
  while read -r dev; do
    [ -n "$dev" ] || continue
    systemd-cryptenroll "$dev" --wipe-slot=tpm2
    ok "$dev: TPM unlock removed"
  done < <(luks_devices)
}

case ${1:-help} in
  status) cmd_status ;;
  enroll) cmd_enroll ;;
  tpm) shift; cmd_tpm "$@" ;;
  tpm-remove) cmd_tpm_remove ;;
  firmware) systemctl reboot --firmware-setup ;;
  help|-h|--help) usage ;;
  *) usage; exit 2 ;;
esac
