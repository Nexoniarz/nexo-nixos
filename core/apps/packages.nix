{ config, pkgs, ... }:

{
  services.mullvad-vpn = {
    enable = true;
    gui.enable = true;
  };

  users.users.${config.nexo.mainUser}.packages = with pkgs; [
    brightnessctl
    ddcutil
    lm_sensors
    networkmanager
    xdg-user-dirs

    blender
    gimp
    inkscape
    krita
    vesktop
    tor-browser
    ffmpeg-full
    vlc
    filezilla
    chromium
    obs-studio
    lmms
    monero-gui

    # Radio
    sdrpp
    rtl_433
  ];

  environment.systemPackages = with pkgs; [
    # System
    git
    gh
    vim
    efibootmgr
    pciutils
    psmisc
    usbutils
    file
    firejail
    gnupg

    # Archives
    kdePackages.ark
    p7zip
    unzip
    unrar

    # Everyday Qt applications. Keep specialized tools where needed.
    kdePackages.kate     # text editor
    kdePackages.okular                # PDF, DjVu, EPUB, comics
    kdePackages.gwenview               # images: viewer and editor
    strawberry             # music
    qalculate-qt        # calculator
    libreoffice-qt       # Qt build
    lmstudio
    nexopass-gui
  ];
}
