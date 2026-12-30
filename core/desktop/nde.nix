{ inputs, pkgs, ... }:

# The Nexo Desktop Environment. Its own programs replace those of Xfce and some
# of KDE's: files, terminal, pictures, screenshots, task manager, calculator,
# Bluetooth, clipboard, lock screen and settings.
#
# To go back: the previous generation in Limine still has Xfce.
let
  appearance = import ./theme { inherit pkgs; };
in
{
  imports = [ inputs.nde.nixosModules.default ];

  services.xserver.desktopManager.nde.enable = true;

  services.xserver.xkb = {
    layout = "pl";
    variant = "";
  };

  # Gamepad input isn't keyboard/mouse activity to X, so the screen would go
  # dark or lock mid-game while only the controller is used. joystickwake
  # watches gamepads and resets the idle timer (xset s reset, dpms force on).
  systemd.user.services.joystickwake = {
    description = "Keep the screen awake while a gamepad is used";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session-pre.target" ];
    path = [ pkgs.xset ];
    serviceConfig = {
      ExecStart = "${pkgs.joystickwake}/bin/joystickwake";
      Restart = "on-failure";
    };
  };

  # Popups when the wireless mouse's battery is low, almost empty or full.
  systemd.user.services.nexo-mouse-battery = {
    description = "Wireless mouse battery popups";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session-pre.target" ];
    serviceConfig = {
      ExecStart = "/run/current-system/sw/bin/nexo-mouse-battery watch";
      Restart = "on-failure";
    };
  };

  # NDE lists disks but doesn't start UDisks, which otherwise only runs once
  # something asks for it: the disks were missing from NexoFiles and the desktop.
  systemd.services.udisks2.wantedBy = [ "graphical.target" ];

  environment.systemPackages = [
    appearance.icons.package
    appearance.cursor.package
  ];

  # NDE colours GTK and Qt programs itself. This is only what it leaves alone:
  # the icons and pointer until others are chosen, and no lists of recent files.
  environment.etc."xdg/gtk-3.0/settings.ini".text = ''
    [Settings]
    gtk-icon-theme-name=${appearance.icons.name}
    gtk-cursor-theme-name=${appearance.cursor.name}
    gtk-cursor-theme-size=${toString appearance.cursor.size}
    gtk-recent-files-enabled=0
    gtk-recent-files-max-age=0
  '';
  environment.etc."xdg/kdeglobals".text = ''
    [Icons]
    Theme=${appearance.icons.name}
    [RecentDocuments]
    UseRecent=false
    MaxEntries=0
  '';
}
