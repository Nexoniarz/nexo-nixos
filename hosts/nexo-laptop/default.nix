# ASUS TUF Gaming A15 (FA507NU) — Ryzen 5 7535HS, Radeon 680M iGPU drives
# the panel, RTX 4050 Max-Q is offload-only (`nvidia-offload <command>`).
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
      laptop = true;              # suspend/resume and dGPU power-down
    };
  };

  # asusctl (fan curves, keyboard backlight, battery charge limit) and
  # supergfxctl (dGPU power-state switching), from asus-linux.org.
  services.asusd.enable = true;
  services.supergfxd.enable = true;

  system.stateVersion = lib.mkDefault "26.05";
}
