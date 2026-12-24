{ lib, pkgs, ... }:

let
  # Prefer NixOS setuid wrappers and declared dependencies; retain the session PATH.
  tool = name: deps: pkgs.writeShellScriptBin name ''
    export PATH="/run/wrappers/bin:${lib.makeBinPath deps}:$PATH"
    ${builtins.readFile (./. + "/${name}.sh")}
  '';
in
{
  imports = [ ./app-routing.nix ];

  environment.systemPackages = with pkgs; [
    gocryptfs
    exiftool
    (tool "vault-toggle" [ coreutils util-linux findutils gocryptfs ])
    (tool "strip-metadata" [ coreutils findutils exiftool ])
    (tool "nexo-detect-os" [ coreutils util-linux findutils gnused jq git ])
    (tool "nexo-secureboot" [ coreutils util-linux gawk jq sbctl systemd e2fsprogs ])
    (tool "nexo-rebuild" [ coreutils inetutils ])
    (tool "nexo-mouse-battery" [ coreutils gawk gnugrep libnotify xfconf ])
    (tool "nexo-accounts" [ coreutils gawk gnugrep jq gum git shadow getent inetutils ])
    # The live build screen (and Dependency Dash) from the installer.
    (pkgs.writeShellScriptBin "nexo-update" ''
      export PATH="/run/wrappers/bin:${lib.makeBinPath [ coreutils gnused gnugrep gawk findutils jq gum git gh nvd python3 inetutils nix ]}:$PATH"
      export NEXO_FUN=${../../installer/fun.py}
      ${builtins.readFile ./nexo-update.sh}
    '')
  ];
}
