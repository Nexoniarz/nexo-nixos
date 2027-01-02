{ config, lib, pkgs, ... }:

# XPrism as the X server for the whole desktop (NexoLogin's login screen and
# the NDE session). The package itself is in ../pkgs/xprism.
#
# XPrism's driver ABI is newer than stock Xorg's, so drivers built for stock
# Xorg don't load. The input drivers are rebuilt against XPrism here, and the
# iGPU uses modesetting (built into XPrism) instead of xf86-video-amdgpu.
#
# If XPrism ever fails to start, the screen stays black: switch to a TTY
# with Ctrl+Alt+F3, or pick the previous generation in Limine.
let
  inherit (config.nexo.graphics) igpu nvidia;
  igpuVendorId = if igpu.vendor == "amd" then "0x1002" else "0x8086";
  nvidiaDisplay = nvidia.enable && nvidia.displayBusId != null;
  nvidiaDisplayDriver = "nvidia-outputs";
  xprism = pkgs.xprism;
  forXPrism = drv: drv.override { xorg-server = xprism; };
  inputDrivers = map forXPrism [ pkgs.xf86-input-libinput pkgs.xf86-input-evdev ];

  # Namespaces beyond the root one: sandboxes, Flatpak apps, etc. Syntax in
  # XPrism's Xext/namespace/ns.conf.example and doc/Xnamespace.md. Empty for
  # now; xprism-control-panel and xprismctl work with just the root one.
  extraNamespaces = "";

  # XPrism's namespaces (X-NAMESPACE, what XPrism Control manages) are only on
  # when the server starts with -namespace <file>. A client whose cookie isn't
  # in that file lands in the anonymous, confined namespace, and NexoLogin
  # makes a new cookie for every server start, so this wrapper reads it from
  # the -auth file NexoLogin passes and writes it in as the root namespace's.
  # The session gets the same cookie, so the desktop is unconfined. Without
  # a cookie it starts XPrism without namespaces rather than lock everyone out.
  xprismStart = pkgs.writeShellScript "xprism-start" ''
    auth=""
    display=""
    prev=""
    config_index=-1
    args=("$@")
    for i in "''${!args[@]}"; do
      arg=''${args[i]}
      [ "$prev" = "-auth" ] && auth=$arg
      [ "$prev" = "-config" ] && config_index=$i
      case $arg in :[0-9]*) display=$arg ;; esac
      prev=$arg
    done

    # With several people logged in there are several servers, and each finds
    # its display itself: their files have the name of NexoLogin's cookie file.
    name=''${display#:}
    [ -n "$name" ] || name=''${auth##*/}
    [ -n "$name" ] || name=0
    conf=/run/xprism/namespaces-$name.conf
    ${pkgs.coreutils}/bin/mkdir -p -m 700 /run/xprism
    umask 077
    for old in /run/xprism/*-auth-*.conf; do  # of servers that are gone
      cookie=''${old##*-auth-}
      [ -e "/run/nexo-login/auth-''${cookie%.conf}" ] || ${pkgs.coreutils}/bin/rm -f "$old"
    done
    if [ -n "$auth" ]; then
      ${pkgs.xauth}/bin/xauth -f "$auth" list 2>/dev/null |
        ${pkgs.gawk}/bin/awk '$2 == "MIT-MAGIC-COOKIE-1" { print "auth MIT-MAGIC-COOKIE-1 " $3 }' |
        ${pkgs.coreutils}/bin/sort -u > "$conf"
    else
      : > "$conf"
    fi

    # Resolve the display GPU's bus ID every time NexoLogin starts the X server.
    if (( config_index >= 0 )); then
      bus_id=""
      pci_device=/sys/bus/pci/devices/${igpu.pciAddress}
      if [ ! -e "$pci_device" ] || [ "$(<"$pci_device/vendor")" != ${igpuVendorId} ]; then
        # Address changed (BIOS update, new card)? Take the first ${igpu.vendor} display device.
        pci_device=""
        for dev in /sys/bus/pci/devices/*; do
          if [ "$(<"$dev/vendor")" = ${igpuVendorId} ] && [[ "$(<"$dev/class")" == 0x03* ]]; then
            pci_device=$dev; break
          fi
        done
      fi
      if [ -z "$pci_device" ]; then
        # No iGPU (disabled in UEFI): drive the desktop from the GPU the
        # monitor is plugged into, through modesetting on its DRM driver
        # (nvidia-drm needs hardware.nvidia.modesetting, which is on).
        # Without this the server never started: a black screen.
        for dev in /sys/bus/pci/devices/*; do
          [[ "$(<"$dev/class")" == 0x03* ]] || continue
          for status in "$dev"/drm/card*/card*-*/status; do
            if [ "$(<"$status")" = connected ]; then
              pci_device=$dev; break 2
            fi
          done 2>/dev/null
        done
        if [ -z "$pci_device" ]; then
          # no monitor seen yet: the first display GPU with a DRM driver
          for dev in /sys/bus/pci/devices/*; do
            if [[ "$(<"$dev/class")" == 0x03* ]] && [ -d "$dev/drm" ]; then
              pci_device=$dev; break
            fi
          done
        fi
        [ -n "$pci_device" ] &&
          echo "xprism-start: ${igpu.vendor} iGPU not found, using ''${pci_device##*/} for the display" >&2
      fi
      if [ -n "$pci_device" ]; then
        bdf=''${pci_device##*/}
        printf -v bus_id 'PCI:%d:%d:%d' "$((16#''${bdf:5:2}))" "$((16#''${bdf:8:2}))" "$((16#''${bdf:11:1}))"
      else
        echo "xprism-start: no display GPU found" >&2
        exit 1
      fi
      xorg_conf=/run/xprism/xorg-$name.conf
      ${pkgs.gnused}/bin/sed "s/@IGPU_BUS_ID@/$bus_id/g" "''${args[config_index]}" > "$xorg_conf" || exit
      args[config_index]=$xorg_conf
    fi

    if [ -s "$conf" ]; then
      printf '%s\n' ${lib.escapeShellArg extraNamespaces} >> "$conf"
      exec ${xprism}/bin/X -namespace "$conf" "''${args[@]}"
    fi
    echo "xprism-start: no session cookie found, starting without namespaces" >&2
    exec ${xprism}/bin/X "''${args[@]}"
  '';
in
{
  services.xserver.enable = true;

  services.xserver.displayManager.xserverBin = lib.mkForce "${xprismStart}";

  # Replaces the list NixOS builds (stock Xorg's modules, stock input drivers,
  # xf86-video-amdgpu) with XPrism's.
  services.xserver.modules = lib.mkForce ([ xprism ] ++ inputDrivers);

  # The iGPU drives the desktop. An explicitly configured NVIDIA GPU can
  # expose its connectors on the same RandR screen through Reverse PRIME.
  # Both use XPrism's modesetting driver, which respects its namespace checks.
  services.xserver.drivers = lib.mkForce ([
    {
      name = "modesetting";
      display = true;
      modules = [ ];
      deviceSection = ''
        BusID "@IGPU_BUS_ID@"
      '' + lib.optionalString igpu.variableRefresh ''
        Option "VariableRefresh" "true"
      '' + lib.optionalString igpu.legacyModesetting ''
        Option "Atomic" "false"
      '';
      screenSection = lib.optionalString nvidiaDisplay ''
        GPUDevice "Device-${nvidiaDisplayDriver}[0]"
      '';
    }
  ] ++ lib.optional nvidiaDisplay {
    name = nvidiaDisplayDriver;
    driverName = "modesetting";
    display = false;
    modules = [ ];
    deviceSection = ''
      BusID "${nvidia.displayBusId}"
    '';
  });
  # Still in videoDrivers (hardware/nvidia.nix) for the kernel module,
  # Vulkan and CUDA; this tells NixOS not to expect an X driver entry for it.
  services.xserver.externallyConfiguredDrivers =
    lib.optional nvidia.enable "nvidia";
  services.xserver.serverFlagsSection = ''
    Option "AutoAddGPU" "false"
  '';

  # `Xorg` and `X` in PATH are XPrism's, not stock Xorg's.
  services.xserver.excludePackages = [ pkgs.xorg-server pkgs.xterm ];

  # A Wayland display inside the X11 session, for what has no X11 side, such
  # as Waydroid: WX11 shows it as ordinary windows. Programs look for
  # wayland-0 by themselves, and fastfetch and the like took the session for a
  # Wayland one then. With this name, who needs it is told:
  # WAYLAND_DISPLAY=wx11-0 (Waydroid: ../apps/virtualisation.nix).
  systemd.user.services.wx11 = {
    description = "WX11: Wayland applications as X11 windows";
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    unitConfig.ConditionEnvironment = [ "DISPLAY" "!WAYLAND_DISPLAY" ];
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.wx11} --socket wx11-0";
      Restart = "on-failure";
      RestartSec = 2;
      Slice = "session.slice";
    };
  };
  # WAYLAND_DISPLAY stays unset, so the others keep to X11. Where it is set,
  # GTK would try Wayland before X11, so it is told the order. So would NTK,
  # and NDE is made with it: on Wayland its taskbar and settings crash and its
  # desktop is an ordinary window.
  environment.sessionVariables = {
    GDK_BACKEND = "x11,wayland";
    NTK_BACKEND = "x11";
  };

  environment.systemPackages = with pkgs; [
    xprism              # Xorg, Xvfb, xns-listen, xprism-permission-agent
    pkgs.xprism-control # xprism-control-panel (window) and xprismctl
    pkgs.wx11           # Wayland apps as X11 windows

    # X11 utilities
    xdotool
    xclip
    xsel
    wmctrl
    xev
    xprop
    xwininfo
    xkill
    xrandr
    xinput
    xset
    xmodmap
    xdpyinfo
    xhost
  ];
}
