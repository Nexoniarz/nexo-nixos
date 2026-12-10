{ config, pkgs, ... }:

{
  users.users."nexoniarz" = {
    isNormalUser = true;
    description = "Nexoniarz";
    extraGroups = [ "networkmanager" "wheel" "fuse" "i2c" "video" "plugdev" ];
    shell = pkgs.zsh;
  };

  programs.zsh.enable = true;
}
