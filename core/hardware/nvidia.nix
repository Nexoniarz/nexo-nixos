{ config, lib, pkgs, ... }:

# NVIDIA from nixpkgs: the open kernel modules (hardware.nvidia.open), built
# for the normal NixOS kernel. No module signing is needed for Secure Boot:
# the NixOS kernel does not enforce module signatures, and the boot chain is
# protected by Limine's enrolled hashes (../boot/default.nix).
#
# `nvidia-offload <cmd>` runs apps on the dGPU. Vulkan and CUDA also see it
# directly. For display outputs, XPrism uses the built-in modesetting driver.
let
  nv = config.nexo.graphics.nvidia;
in
lib.mkIf nv.enable {
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    package = config.boot.kernelPackages.nvidiaPackages.stable;
    open = true;
    modesetting.enable = true;
    nvidiaSettings = true;
    # Suspend/resume: save VRAM to /var/tmp instead of losing it.
    powerManagement.enable = nv.laptop;
  };

  environment.systemPackages = [
    (pkgs.writeShellScriptBin "nvidia-offload" ''
      export __NV_PRIME_RENDER_OFFLOAD=1
      export __GLX_VENDOR_LIBRARY_NAME=nvidia
      export __VK_LAYER_NV_optimus=NVIDIA_only
      exec "$@"
    '')
  ];
}
