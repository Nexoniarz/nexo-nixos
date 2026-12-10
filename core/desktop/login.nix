{ pkgs, ... }:

# LightDM with Slick Greeter: a centered login box on a full-screen
# background, styled like the desktop. LightDM starts the X server (XPrism,
# see xprism.nix) for the greeter and hands it over to the Xfce session.
let
  appearance = import ./theme { inherit pkgs; };
in
{
  services.xserver.displayManager.lightdm = {
    enable = true;
    greeters.slick = {
      enable = true;
      theme = appearance.gtk;
      iconTheme = appearance.icons;
      cursorTheme = appearance.cursor;
      font = { package = pkgs.inter; name = "Inter 11"; };
      extraConfig = ''
        background-color=#1e1e2e
        draw-grid=false
        show-hostname=false
        clock-format=%H:%M  %A, %d %B
      '';
    };
  };

  services.displayManager.defaultSession = "xfce";
}
