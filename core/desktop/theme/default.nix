{ pkgs }:

{
  gtk = {
    package = pkgs.catppuccin-gtk.override {
      variant = "mocha";
      accents = [ "blue" ];
      size = "standard";
      tweaks = [ ];
    };
    name = "catppuccin-mocha-blue-standard+default";
  };
  icons = {
    package = pkgs.runCommand "colloid-dark-icons" { } ''
      mkdir -p "$out/share/icons"
      cp -as ${pkgs.colloid-icon-theme}/share/icons/. "$out/share/icons/"
      if [ ! -f "$out/share/icons/Colloid-Dark/index.theme" ]; then
        test -f "$out/share/icons/Colloid-dark/index.theme"
        ln -s Colloid-dark "$out/share/icons/Colloid-Dark"
      fi
    '';
    name = "Colloid-Dark";
  };
  cursor = {
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 24;
  };
}
