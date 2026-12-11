# ASUS TUF Gaming A15 (FA507NU) — Ryzen 5 7535HS, Radeon 680M drives the
# internal panel and the RTX 4050 Max-Q drives the HDMI port.
{ lib, ... }:

{
  networking.hostName = "nexo-laptop";

  nexo.graphics = {
    igpu = {
      vendor = "amd";
      pciAddress = "0000:35:00.0";
    };
    nvidia = {
      enable = true;
      displayBusId = "PCI:1:0:0";
      laptop = true;              # suspend/resume and dGPU power-down
    };
  };

  # asusctl (fan curves, keyboard backlight, battery charge limit) and
  # supergfxctl (dGPU power-state switching), from asus-linux.org.
  services.asusd.enable = true;
  services.supergfxd.enable = true;

  system.stateVersion = lib.mkDefault "26.05";
}
