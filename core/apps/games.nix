{ config, lib, pkgs, ... }:

{
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;

    # nexo.graphics.nvidia.steamOffload: games render on the RTX, Vulkan and
    # OpenGL alike. OpenGL offload needs no NVIDIA X driver: XPrism
    # (modesetting + glamor on the iGPU) offers DRI3 and Present, and
    # NVIDIA's libGLX renders on the RTX and hands its frames over through
    # them (what `nvidia-offload` does). Otherwise use `nvidia-offload
    # %command%` per game.
    package = lib.mkIf config.nexo.graphics.nvidia.steamOffload (pkgs.steam.override {
      extraEnv = {
        __VK_LAYER_NV_optimus = "NVIDIA_only";
        __NV_PRIME_RENDER_OFFLOAD = "1";
        __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      };
    });
  };

  # FPS/frame-time overlay: `mangohud %command%` in a Steam game's launch
  # options, or `mangohud <game>`. Steam's sandbox finds it through
  # extraPackages; Shift_R+F12 toggles it.
  programs.steam.extraPackages = [ pkgs.mangohud ];

  users.users.${config.nexo.mainUser}.packages = with pkgs; [
    mangohud
    prismlauncher
    osu-lazer-bin
  ];
}
