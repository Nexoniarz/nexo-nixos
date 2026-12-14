# XPrism Control (https://github.com/XPrismOrg/xprism-control): shows and
# changes namespaces, permissions, connected apps and display settings while
# XPrism runs. `xprism-control-panel` is the GTK 4 window, `xprismctl` the
# terminal version. The source is the flake input `xprism-control`, updated
# the same way as ../xprism.
{
  release,
  lib,
  stdenv,
  meson,
  ninja,
  pkg-config,
  wrapGAppsHook4,
  libxcb,
  gtk4,
}:

stdenv.mkDerivation rec {
  pname = "xprism-control";
  inherit (release) version src;

  strictDeps = true;
  nativeBuildInputs = [ meson ninja pkg-config wrapGAppsHook4 ];
  buildInputs = [ libxcb gtk4 ];

  meta = {
    description = "Control panel and CLI for the XPrism X server";
    homepage = "https://github.com/XPrismOrg/xprism-control";
    platforms = lib.platforms.linux;
  };
}
