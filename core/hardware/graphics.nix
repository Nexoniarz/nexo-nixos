{ config, lib, pkgs, ... }:

# The iGPU runs the desktop through XPrism (../desktop/xprism.nix).
# NVIDIA cards support render offload and can drive their own display outputs.
let
  igpu = config.nexo.graphics.igpu;
in
{
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    # Intel VA-API (iHD) for video decode in Firefox, mpv, OBS...
    extraPackages = lib.optionals (igpu.vendor == "intel") [ pkgs.intel-media-driver ];
    extraPackages32 = lib.optionals (igpu.vendor == "intel") [ pkgs.pkgsi686Linux.intel-media-driver ];
  };

  services.xserver.videoDrivers = lib.mkDefault [ "modesetting" ];

  environment.systemPackages = with pkgs; [
    vulkan-tools   # vulkaninfo --summary: check every GPU is visible
    libva-utils    # vainfo: check video decoding
  ]
  ++ lib.optional (igpu.vendor == "amd") amdgpu_top
  ++ lib.optional (igpu.vendor == "intel") intel-gpu-tools;
}
