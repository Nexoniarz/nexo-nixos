# Everything every machine gets. Device-specific parts live in hosts/<name>.
{
  imports = [
    ./options.nix
    ./boot
    ./system
    ./hardware
    ./desktop
    ./apps
    ./pkgs
    ./tools
  ];
}
