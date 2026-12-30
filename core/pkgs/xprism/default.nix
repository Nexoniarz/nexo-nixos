# XPrism (https://github.com/XPrismOrg/xserver): the X server, forked from
# XLibre. Built with nixpkgs' own xorg-server recipe (same dependencies and
# install layout) on XPrism's source.
#
# The source is the flake input `xprism`, at XPrism's newest release:
# `nexo-update --full` updates it (see ../default.nix).
{
  release,
  lib,
  xorg-server,
  libbsd,
  nettle,
  xkbcomp,
  xkeyboard-config,
}:

xorg-server.overrideAttrs (old: rec {
  pname = "xprism";
  inherit (release) version src;

  patches = [ ];
  buildInputs = old.buildInputs ++ [ libbsd nettle ];

  # Only the servers in use: Xorg (the desktop) and Xvfb (headless).
  # XPrism's own defaults cover the rest (Xnamespace, no logind:
  # The login manager starts the server as root).
  mesonFlags = [
    "-Dxorg=true"
    "-Dxvfb=true"
    "-Dglamor=true"
    "-Dseatd_libseat=false"
    "-Dtests=false"
    "-Ddocs=false"
    "-Ddevel-docs=false"
    "-Ddocs-pdf=false"

    "-Dlog_dir=/var/log"
    "-Ddefault_font_path="
    "-Dxkb_bin_dir=${xkbcomp}/bin"
    "-Dxkb_dir=${xkeyboard-config}/share/X11/xkb"
    "-Dxkb_output_dir=$out/share/X11/xkb/compiled"
  ];

  doCheck = false;

  meta = old.meta // {
    description = "X11 display server, forked from XLibre";
    homepage = "https://github.com/XPrismOrg/xserver";
    mainProgram = "X";
  };
})
