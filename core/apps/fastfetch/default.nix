{ pkgs, ... }:

{
  environment.systemPackages = [ pkgs.fastfetch ];
  environment.etc."xdg/fastfetch/config.jsonc".source = ./config.jsonc;
}
