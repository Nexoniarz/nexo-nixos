{ config, pkgs, ... }:

{
  users.users.${config.nexo.mainUser}.packages = with pkgs; [
    glibc
    musl
    cmake
    gnumake
    gcc
    python3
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
