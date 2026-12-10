{ lib, pkgs, ... }:

let
  # Prefer NixOS setuid wrappers and declared dependencies; retain the session PATH.
  tool = name: deps: pkgs.writeShellScriptBin name ''
    export PATH="/run/wrappers/bin:${lib.makeBinPath deps}:$PATH"
    ${builtins.readFile (./. + "/${name}.sh")}
  '';
in
{
  environment.systemPackages = with pkgs; [
    gocryptfs
    exiftool
    (tool "vault-toggle" [ coreutils util-linux findutils gocryptfs ])
    (tool "strip-metadata" [ coreutils findutils exiftool ])
    (tool "nexo-detect-os" [ coreutils util-linux findutils gnused jq git ])
    (tool "nexo-secureboot" [ coreutils util-linux gawk jq sbctl systemd ])
    (tool "nexo-rebuild" [ coreutils inetutils ])
    (tool "nexo-accounts" [ coreutils gawk gnugrep jq gum git shadow getent inetutils ])
  ];
}
