# Everything built from source or from a release download, as packages in
# `pkgs`: pkgs.xprism, pkgs.xprism-control, pkgs.wx11, pkgs.nexopass-gui,
# pkgs.g502-hub.
#
# XPrism and XPrism Control come from the flake inputs of the same names
# (../../flake.nix), at their newest release tags. NexoPass is a release
# download, pinned in nexopass-gui/release.json.
{ inputs, ... }:
let
  # The version a source tree's meson.build declares.
  mesonVersion = src:
    let
      lines = builtins.filter builtins.isString
        (builtins.split "\n" (builtins.readFile "${src}/meson.build"));
      found = builtins.filter (m: m != null)
        (map (builtins.match "[[:space:]]*version: '([0-9.]+)'.*") lines);
    in
    builtins.head (builtins.head found);
  release = src: { inherit src; version = mesonVersion src; };
in
{
  nixpkgs.overlays = [
    (final: prev: {
      xprism = final.callPackage ./xprism { release = release inputs.xprism; };
      xprism-control = final.callPackage ./xprism-control { release = release inputs.xprism-control; };
      wx11 = final.callPackage ./wx11 { };
      nexopass-gui = final.callPackage ./nexopass-gui { };
      g502-hub = final.callPackage ./g502-hub { };

    })
  ];
}
