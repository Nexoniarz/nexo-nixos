{ config, pkgs, ... }:

{
  users.users.${config.nexo.mainUser}.packages = with pkgs; [
    glibc
    musl
    cmake
    gnumake
    gcc
    # The docs build is broken in nixpkgs (Python 3.14.11): Sphinx looks for
    # search_scorer.js relative to the wrong directory. Drop this once fixed.
    (removeAttrs python3 [ "doc" ])
    openjdk25
    go
    claude-code
    codex
    godot_4_7   # pinned to one minor version, projects are converted on upgrade
    vscodium
  ];

  environment.systemPackages = with pkgs; [
    # Reverse engineering
    ghidra
    jdk
    radare2
    binwalk
  ];
}
