# WX11: runs Wayland applications as ordinary X11 windows on XPrism (the
# reverse of XWayland). Built from xserver's wx11/ directory, same release
# as ../xprism. The session starts it (../../desktop/xprism.nix):
#   WAYLAND_DISPLAY=wayland-0 some-wayland-app
{ lib, rustPlatform, pkg-config, libxkbcommon, xprism }:

rustPlatform.buildRustPackage {
  pname = "wx11";
  inherit (xprism) version;

  src = "${xprism.src}/wx11";
  cargoLock.lockFile = "${xprism.src}/wx11/Cargo.lock";

  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ libxkbcommon ];

  meta = {
    description = "Wayland applications as X11 windows on XPrism";
    homepage = "https://github.com/XPrismOrg/xserver/tree/main/wx11";
    license = lib.licenses.mit;
    mainProgram = "wx11";
    platforms = lib.platforms.linux;
  };
}
