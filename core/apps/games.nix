{ config, lib, pkgs, ... }:

let
  nv = config.nexo.graphics.nvidia;

  # The package with all its programs started on the NVIDIA GPU (menu entries
  # included), where steamOffload is on. For a new game: (onNvidia pkgs.game)
  onNvidia = pkg:
    if !nv.steamOffload then pkg else pkgs.symlinkJoin {
      name = "${pkg.name}-on-nvidia";
      paths = [ pkg ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        for program in ${pkg}/bin/*; do
          name=$(basename "$program")
          rm "$out/bin/$name"
          makeWrapper "$program" "$out/bin/$name" ${
            lib.escapeShellArgs (lib.concatLists
              (lib.mapAttrsToList (name: value: [ "--set" name value ]) nv.offloadEnv))
          }
        done
      '';
    };

  # Flatpak games to run on the NVIDIA GPU: Roblox (Sober, Cordial, Vinegar)
  # and the launchers for Windows games.
  nvidiaFlatpaks = [
    "org.vinegarhq.Sober"
    "io.github.luohoa97.Cordial"
    "org.vinegarhq.Vinegar"
    "com.epicgames.launcher"
    "com.usebottles.bottles"
  ];
in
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
    package = lib.mkIf nv.steamOffload (pkgs.steam.override {
      extraEnv = nv.offloadEnv;
    });
  };

  # FPS/frame-time overlay: `mangohud %command%` in a Steam game's launch
  # options, or `mangohud <game>`. Steam's sandbox finds it through
  # extraPackages; Shift_R+F12 toggles it.
  programs.steam.extraPackages = [ pkgs.mangohud ];

  users.users.${config.nexo.mainUser}.packages = with pkgs; [
    mangohud
    (onNvidia prismlauncher)
    (onNvidia osu-lazer-bin)
  ];

  # Flatpaks don't see the system's environment, so they get it as a
  # system-wide override. It is merged with the overrides set in Flatseal.
  systemd.services.flatpak-nvidia-games = lib.mkIf nv.steamOffload {
    description = "Run Flatpak games on the NVIDIA GPU";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = lib.concatMapStringsSep "\n" (app:
      lib.escapeShellArgs ([ "${config.services.flatpak.package}/bin/flatpak" "override" "--system" ]
        ++ lib.mapAttrsToList (name: value: "--env=${name}=${value}") nv.offloadEnv
        ++ [ app ])) nvidiaFlatpaks;
  };
}
