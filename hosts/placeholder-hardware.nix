# Stand-in until install.sh writes this machine's real hardware-configuration.nix
# (fresh install), or copies /etc/nixos/hardware-configuration.nix ("adopt").
{ config, ... }:

{
  assertions = [{
    assertion = false;
    message = ''
      hosts/${config.networking.hostName}/hardware-configuration.nix is missing.
      Run ./install.sh on that machine (it writes the file), or copy the machine's
      /etc/nixos/hardware-configuration.nix there and `git add` it.
    '';
  }];
  fileSystems."/" = { device = "none"; fsType = "tmpfs"; };
  fileSystems."/boot" = { device = "none"; fsType = "vfat"; };
}
