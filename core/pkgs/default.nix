# Everything built from source or from a release download, as packages in
# `pkgs`: pkgs.xprism, pkgs.xprism-control, pkgs.wx11, pkgs.nexopass-gui, pkgs.lazuli.
{
  nixpkgs.overlays = [
    (final: prev: {
      xprism = final.callPackage ./xprism { };
      xprism-control = final.callPackage ./xprism-control { };
      wx11 = final.callPackage ./wx11 { };
      nexopass-gui = final.callPackage ./nexopass-gui { };

    })
  ];
}
