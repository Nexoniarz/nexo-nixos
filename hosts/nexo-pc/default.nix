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

  # zvm_node as an Ollama server (apps look for it on 11434, e.g. Off Grid AI).
  nexo.remote.extraHomePorts = [ 11434 ];

  # Xbox 360 Kinect (audio, motor, camera) for libfreenect without root.
  # (A uaccess tag does not work here: extraRules run after 73-seat-late.)
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02ad|02ae|02b0", GROUP="plugdev", MODE="0660"
  '';

  system.stateVersion = lib.mkDefault "26.11";
}
