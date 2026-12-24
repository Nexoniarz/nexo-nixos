{ lib, pkgs, ... }:

let
  appearance = import ../theme { inherit pkgs; };
  theme = appearance.gtk.name;
  gtkTheme = appearance.gtk.package;
  icons = appearance.icons.name;
  cursor = appearance.cursor.name;

  mochaColorText = builtins.readFile ../theme/mocha.colors;
  mochaColors = pkgs.writeText "mocha.colors" mochaColorText;

  # Apply appearance defaults once, then keep the user's panel layout and shortcuts.
  # Privacy settings are applied at each login; xfwm4's compositor stays enabled.
  xfceDefaults = pkgs.writeShellScript "xfce-defaults" ''
    done=''${XDG_CONFIG_HOME:-$HOME/.config}/xprism/xfce-defaults-done
    q=${pkgs.xfconf}/bin/xfconf-query
    setting() { "$q" -c "$1" -p "$2" -n -t "$3" -s "$4"; }

    appearance="''${XDG_CONFIG_HOME:-$HOME/.config}/xprism/xfce-mocha-defaults-v3-done"
    if [ ! -e "$appearance" ]; then
      setting xsettings /Net/ThemeName string ${theme}
      setting xsettings /Net/IconThemeName string ${icons}
      setting xsettings /Gtk/CursorThemeName string ${cursor}
      setting xsettings /Gtk/CursorThemeSize int ${toString appearance.cursor.size}
      setting xfwm4 /general/theme string ${theme}
      mkdir -p "$(dirname "$appearance")" && touch "$appearance"
    fi
    # No persistent clipboard, recent file list, or saved desktop session.
    setting xsettings /Gtk/RecentFilesEnabled bool false
    setting xsettings /Gtk/RecentFilesMaxAge int 0
    setting xfce4-session /general/SaveOnExit bool false
    setting xfce4-session /general/AutoSave bool false
    setting thunar /last-restore-tabs bool false
    for prop in /last-tabs-left /last-tabs-right; do
      $q -c thunar -p "$prop" -r 2>/dev/null || true
    done
    # Remove stale Clipman panel entries without resetting other plugins.
    for plugin in $($q -c xfce4-panel -l -v | awk '$2 == "clipman" && $1 ~ /^\/plugins\/plugin-[0-9]+$/ {print $1}'); do
      id="''${plugin##*-}"
      for prop in $($q -c xfce4-panel -l | grep -E '^/panels/panel-[0-9]+/plugin-ids$'); do
        # xfconf-query prints an array header followed by one ID per line.
        values=$(LC_ALL=C $q -c xfce4-panel -p "$prop" | grep -E '^[0-9]+$' || true)
        args=()
        found=false
        for value in $values; do
          if [ "$value" = "$id" ]; then found=true; else args+=(-t int -s "$value"); fi
        done
        if $found && [ "''${#args[@]}" -gt 0 ]; then
          $q -c xfce4-panel -p "$prop" -a "''${args[@]}"
        elif $found; then
          $q -c xfce4-panel -p "$prop" -r
        fi
      done
      $q -c xfce4-panel -p "$plugin" -r -R 2>/dev/null || true
    done
    # Whisker uses xfconf on current releases. Keep favorites and disable Recent.
    for plugin in $($q -c xfce4-panel -l -v | awk '$2 == "whiskermenu" && $1 ~ /^\/plugins\/plugin-[0-9]+$/ {print $1}'); do
      setting xfce4-panel "$plugin/recent-items-max" int 0
      $q -c xfce4-panel -p "$plugin/recent" -r 2>/dev/null || true
    done
    # The stock Xfce clipboard manager is disabled in the session environment.
    # XPrism has no compositor of its own: xfwm4 draws shadows and
    # transparency
    setting xfwm4 /general/use_compositing bool true

    # The wireless mouse's battery in the panel. Added once, on the first login
    # with such a mouse; remove it from the panel and it stays away.
    battery="''${XDG_CONFIG_HOME:-$HOME/.config}/xprism/mouse-battery-panel-done"
    if [ ! -e "$battery" ] && nexo-mouse-battery >/dev/null 2>&1 && nexo-mouse-battery add-to-panel; then
      mkdir -p "$(dirname "$battery")" && touch "$battery"
    fi
    [ -e "$done" ] && exit 0

    # Windows, KDE-style: Super+drag moves (Super+right-drag resizes)
    # instead of Alt, so apps keep Alt+drag. Dragging a window to the screen
    # edge tiles it instead of jumping to the next workspace, and
    # Super+scroll / scrolling on a title bar don't zoom or roll up windows.
    setting xfwm4 /general/easy_click string Super
    setting xfwm4 /general/wrap_windows bool false
    setting xfwm4 /general/tile_on_move bool true
    setting xfwm4 /general/zoom_desktop bool false
    setting xfwm4 /general/mousewheel_rollup bool false

    # Keyboard shortcuts. Xfce uses the "custom" set only once it holds a
    # full copy of the defaults (what Settings does on the first change), so
    # copy them, then change ours.
    for group in commands xfwm4; do
      $q -c xfce4-keyboard-shortcuts -l -v | grep "^/$group/default/" |
        while read -r prop value; do
          case $value in true|false) type=bool ;; *) type=string ;; esac
          setting xfce4-keyboard-shortcuts "''${prop/\/default\//\/custom\/}" $type "$value"
        done
      setting xfce4-keyboard-shortcuts /$group/custom/override bool true
    done
    key() { setting xfce4-keyboard-shortcuts "/$1/custom/$2" string "$3"; }

    key commands Print "spectacle"
    key commands "<Shift>Print" "spectacle -r"
    key commands "<Alt>Print" "spectacle -a"
    key commands "<Shift><Super>s" "spectacle -r"   # region, like Win+Shift+S
    key commands Super_L "xfce4-popup-whiskermenu"
    key commands "<Primary><Alt>t" "xfce4-terminal"
    key xfwm4 "<Super>Left" tile_left_key
    key xfwm4 "<Super>Right" tile_right_key
    key xfwm4 "<Super>Up" maximize_window_key
    key xfwm4 "<Super>Down" hide_window_key
    key xfwm4 "<Super>d" show_desktop_key

    mkdir -p "$(dirname "$done")" && touch "$done"
  '';

  # The panel Xfce creates at first login, with the Whisker menu (search,
  # favourites; opened by the Super key) instead of the plain app menu.
  panelDefaults = pkgs.runCommand "xfce4-panel-default.xml" { } ''
    sed 's/value="applicationsmenu"/value="whiskermenu"/' \
      ${pkgs.xfce4-panel}/etc/xdg/xfce4/panel/default.xml > $out
  '';
in
{
  services.xserver.desktopManager.xfce.enable = true;
  # Spectacle (below) takes screenshots instead.
  environment.xfce.excludePackages = [ pkgs.xfce4-screenshooter pkgs.xfce4-clipman-plugin ];

  # XScreenSaver instead of xfce4-screensaver (which has hardly any
  # screensavers). Both can't run at once: xscreensaver refuses to start
  # while xfce4-screensaver is up. Settings: xscreensaver-settings.
  # Xfce's lock (xflock4) falls back to xscreensaver-command -lock.
  services.xserver.desktopManager.xfce.enableScreensaver = false;
  services.xscreensaver.enable = true;

  # Gamepad input isn't keyboard/mouse activity to X, so xfce4-power-manager
  # turned the screen off (and XScreenSaver started) mid-game while only the
  # controller was used. joystickwake watches gamepads and resets the idle
  # timer (xset s reset, dpms force on, xscreensaver-command -deactivate).
  systemd.user.services.joystickwake = {
    description = "Keep the screen awake while a gamepad is used";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session-pre.target" ];
    path = with pkgs; [ xset xscreensaver ];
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

  services.xserver.xkb = {
    layout = "pl";
    variant = "";
  };

  programs.thunar.plugins = with pkgs; [ thunar-archive-plugin thunar-volman ];
  environment.etc."xdg/xfce4/panel/default.xml".source = panelDefaults;

  services.tumbler.enable = true;
  services.gvfs.enable = true;

  environment.systemPackages = with pkgs; [
    xfce4-whiskermenu-plugin   # searchable app menu
    xfce4-pulseaudio-plugin    # volume in the panel
    xfce4-genmon-plugin        # mouse battery in the panel (nexo-mouse-battery)
    kdePackages.spectacle      # screenshots (KDE's tool, works on X11)
    kdePackages.qqc2-desktop-style   # Qt Quick style for KDE apps (Spectacle)
    xfce4-taskmanager
    xscreensaver

    gtkTheme
    catppuccin-qt5ct
    libsForQt5.qt5ct
    qt6Packages.qt6ct
    (runCommand "catppuccin-mocha-kde-colors" {} ''
      mkdir -p $out/share/color-schemes
      cp ${mochaColors} $out/share/color-schemes/CatppuccinMochaBlue.colors
    '')
    appearance.icons.package
    kdePackages.plasma-integration.qt5
    appearance.cursor.package
    xfconf                     # also used by Fastfetch

    (makeAutostartItem {
      name = "xfce-defaults";
      package = makeDesktopItem {
        name = "xfce-defaults";
        desktopName = "Xfce defaults for XPrism";
        exec = "${xfceDefaults}";
        noDisplay = true;
        onlyShowIn = [ "XFCE" ];
      };
    })
  ];

  # Select the widget style locally, not through QT_STYLE_OVERRIDE.
  qt = {
    enable = true;
    platformTheme = "kde";
    style = null;
  };
  # KIconThemes detects the exact KDE platform plugin name.
  environment.variables.QT_QPA_PLATFORMTHEME = lib.mkForce "kde";
  environment.etc."xdg/kdeglobals".text = mochaColorText + ''
    [Icons]
    Theme=Colloid-Dark
    [KDE]
    widgetStyle=Fusion
    [UiSettings]
    ColorScheme=CatppuccinMochaBlue
    [RecentDocuments]
    UseRecent=false
    MaxEntries=0
  '';
  environment.sessionVariables = {
    QT_QUICK_CONTROLS_STYLE = "org.kde.desktop";
    # Keep ordinary copy/paste, but do not retain selections after the owner exits.
    XFSETTINGSD_NO_CLIPBOARD = "1";
  };

  # GTK defaults for new profiles. Existing profiles are updated at login.
  environment.etc."xdg/gtk-3.0/settings.ini".text = ''
    [Settings]
    gtk-theme-name=${theme}
    gtk-icon-theme-name=${icons}
    gtk-cursor-theme-name=${cursor}
    gtk-cursor-theme-size=${toString appearance.cursor.size}
    gtk-recent-files-enabled=0
    gtk-recent-files-max-age=0
  '';
  environment.etc."xdg/autostart/xfce4-clipman-plugin-autostart.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Clipboard Manager
    Hidden=true
  '';

  environment.etc."xdg/qt5ct/qt5ct.conf".text = ''
    [Appearance]
    style=Fusion
    icon_theme=Colloid-Dark
    custom_palette=true
    color_scheme_path=${pkgs.catppuccin-qt5ct}/share/qt5ct/colors/catppuccin-mocha-blue.conf
  '';
  environment.etc."xdg/qt6ct/qt6ct.conf".text = ''
    [Appearance]
    style=Fusion
    icon_theme=Colloid-Dark
    custom_palette=true
    color_scheme_path=${pkgs.catppuccin-qt5ct}/share/qt6ct/colors/catppuccin-mocha-blue.conf
  '';

  services.xserver.displayManager.sessionCommands = ''
    export QT_QPA_PLATFORMTHEME=kde
    unset QT_STYLE_OVERRIDE
    export XFSETTINGSD_NO_CLIPBOARD=1
    # Run before the panel and file manager start; only update privacy-related keys.
    ${pkgs.python3}/bin/python3 ${./privacy.py} || echo "Xfce privacy setup needs attention" >&2
    cfg="''${XDG_CONFIG_HOME:-$HOME/.config}"
    marker="$cfg/xprism/mocha-qt-defaults-v6-done"
    if [ ! -e "$marker" ]; then
      for file in qt5ct/qt5ct.conf qt6ct/qt6ct.conf; do
        mkdir -p "$cfg/$(dirname "$file")"
        install -m 644 /etc/xdg/"$file" "$cfg/$file"
      done
      mkdir -p "$cfg/xprism"
      mkdir -p "''${XDG_DATA_HOME:-$HOME/.local/share}/color-schemes"
      install -m 644 ${mochaColors} "''${XDG_DATA_HOME:-$HOME/.local/share}/color-schemes/CatppuccinMochaBlue.colors"
      ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 --file kdeglobals --group General --key ColorScheme CatppuccinMochaBlue
      ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 --file kdeglobals --group Icons --key Theme Colloid-Dark
      ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 --file kdeglobals --group KDE --key widgetStyle Fusion
      ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 --file kdeglobals --group UiSettings --key ColorScheme CatppuccinMochaBlue
      # Replace old per-application scheme selections, leaving other preferences alone.
      for app in katerc arkrc okularrc gwenviewrc dolphinrc spectaclerc; do
        if [ -f "$cfg/$app" ]; then
          ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 --file "$app" --group UiSettings --key ColorScheme CatppuccinMochaBlue
          ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 --file "$app" --group Icons --key Theme Colloid-Dark
        fi
      done
      group=""
      while IFS= read -r line; do
        case "$line" in
          \[Colors:Header\]\[Inactive\]) group="" ;;
          \[Colors:*\]|\[ColorEffects:*\]|\[WM\]) group="''${line#\[}"; group="''${group%\]}" ;;
          \[*\]) group="" ;;
          *=*) if [ -n "$group" ]; then
            ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 --file kdeglobals --group "$group" --key "''${line%%=*}" "''${line#*=}"
          fi ;;
        esac
      done < ${mochaColors}
      rm -f "''${XDG_CACHE_HOME:-$HOME/.cache}"/icon-cache.kcache "''${XDG_CACHE_HOME:-$HOME/.cache}"/ksycoca5_* "''${XDG_CACHE_HOME:-$HOME/.cache}"/ksycoca6_*
      touch "$marker"
    fi
    mkdir -p "$cfg/gtk-3.0"
    css="$cfg/gtk-3.0/gtk.css"
    if ! grep -Fq 'xprism-panel.css' "$css" 2>/dev/null; then
      tmp=$(mktemp "$cfg/gtk-3.0/gtk.css.XXXXXX")
      printf '%s\n' '@import url("xprism-panel.css");' > "$tmp"
      if [ -f "$css" ]; then cat "$css" >> "$tmp"; fi
      mv "$tmp" "$css"
    fi
    install -m 644 /etc/xdg/xprism-panel.css "$cfg/gtk-3.0/xprism-panel.css"
  '';

  environment.etc."xdg/xprism-panel.css".text = ''
    .xfce4-panel, .xfce4-panel.background {
      border: none;
      box-shadow: none;
      background-image: none;
    }
    .xfce4-panel button {
      border-color: transparent;
      box-shadow: none;
    }
  '';

  environment.extraInit = ''
    export XDG_DATA_DIRS="$XDG_DATA_DIRS:${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}"
  '';
}
