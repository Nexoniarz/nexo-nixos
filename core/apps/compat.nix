{ pkgs, ... }:

{
  environment.systemPackages = [ pkgs.wineWow64Packages.stable ];

  # Lets non-Nix binaries (e.g. the Tor Browser bundle) find an FHS linker.
  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
    glib gtk3 gdk-pixbuf pango cairo atk
    dbus dbus-glib fontconfig freetype
    libx11 libxext libxrender libxtst
    libxi libxcomposite libxdamage libxfixes
    libxrandr libxcursor libxcb libxkbcommon
    alsa-lib mesa zlib stdenv.cc.cc
  ];

  # Registers AppImages with binfmt_misc, so ./Foo.AppImage (or a double-click
  # in the file manager) runs straight through appimage-run's FHS environment.
  programs.appimage.enable = true;
  programs.appimage.binfmt = true;
}
