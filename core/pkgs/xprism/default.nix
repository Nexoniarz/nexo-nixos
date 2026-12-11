# XPrism (https://github.com/XPrismOrg/xserver): the X server, forked from
# XLibre. Built with nixpkgs' own xorg-server recipe (same dependencies and
# install layout) on XPrism's source.
#
# To update: change `version`, set `hash = lib.fakeHash;`, rebuild, and copy
# the real hash from the error message.
{
  lib,
  xorg-server,
  fetchFromGitHub,
  libbsd,
  nettle,
  xkbcomp,
  xkeyboard-config,
}:

xorg-server.overrideAttrs (old: rec {
  pname = "xprism";
  version = "26.12.01.01";

  src = fetchFromGitHub {
    owner = "XPrismOrg";
    repo = "xserver";
    tag = "v${version}";
    hash = "sha256-tEGstXLa3EgQN3O6tTAbE8KtYetQ86RCNLEJ/k2LxsI=";
  };

  patches = [ ];
  buildInputs = old.buildInputs ++ [ libbsd nettle ];

  # Only the servers in use: Xorg (the desktop) and Xvfb (headless).
  # XPrism's own defaults cover the rest (Xnamespace, no logind:
  # LightDM starts the server as root).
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
