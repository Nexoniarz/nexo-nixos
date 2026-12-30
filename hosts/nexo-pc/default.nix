# NexoPC — AMD Ryzen 7 5700G (Radeon Vega 8 iGPU runs the desktop),
# Gigabyte B550 AORUS ELITE AX V2, RTX 3060 Ti 8 GB + RTX 3060 12 GB
# for games and LLMs (render offload). Needs in the BIOS: Integrated
# Graphics = Forced/Enabled, primary display = IGD/iGPU.
{ lib, ... }:

{
  networking.hostName = "nexo-pc";

  nexo.graphics = {
    igpu = {
      vendor = "amd";
      pciAddress = "0000:08:00.0";
      variableRefresh = true;    # FreeSync on the AOC (tested with XPrism)
      # 2026-11-29: video blinked (old/black frames) with atomic modesetting.
      legacyModesetting = true;
    };
    nvidia = {
      enable = true;
      steamOffload = true;        # all of Steam renders on the RTX
    };
  };

  # Text consoles (Ctrl+Alt+F1-F6) on the iGPU, which has the monitor: fb1.
  # The kernel takes the RTX (fb0) as the primary card, so they were drawn
  # where nobody sees them, and the last picture of the desktop stood still.
  boot.kernelParams = [ "fbcon=map:1" ];

  # zvm_node as an Ollama server (apps look for it on 11434, e.g. Off Grid AI).
  nexo.remote.extraHomePorts = [ 11434 ];

  # Xbox 360 Kinect (audio, motor, camera) for libfreenect without root.
  # (A uaccess tag does not work here: extraRules run after 73-seat-late.)
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02ad|02ae|02b0", GROUP="plugdev", MODE="0660"

    # Goodram SSD (LUKS2 and the Btrfs inside): let the logged-in user unlock
    # and mount it from the file manager without the admin password.
    SUBSYSTEM=="block", ENV{ID_FS_UUID}=="b0fbc615-a609-449e-824a-19cb3f190c22|e67701ea-ccdf-433a-a106-bba30a50e9e3", ENV{UDISKS_SYSTEM}="0"
  '';

  # Goodram CX400 1 TB: LUKS2 > Btrfs. Opened on demand with its passphrase.
  # No key file here: the system disk is not encrypted, so one would defeat
  # the encryption. noauto + nofail: boot never waits for this disk.
  fileSystems."/mnt/goodram" = {
    device = "/dev/disk/by-uuid/e67701ea-ccdf-433a-a106-bba30a50e9e3";
    fsType = "btrfs";
    options = [
      "noauto" "nofail" "user" "exec"   # "user" implies noexec, so undo it
      "noatime" "compress=zstd:1"
      "x-gvfs-show" "x-gvfs-name=Goodram"
    ];
  };

  system.stateVersion = lib.mkDefault "26.11";
}
