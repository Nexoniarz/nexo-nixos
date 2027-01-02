{ config, pkgs, ... }:

{
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      package = pkgs.qemu_kvm;
      runAsRoot = false;
      swtpm.enable = true;
    };
  };
  programs.virt-manager.enable = true;

  # Waydroid: Android in a container. On XPrism its window comes through
  # WX11, which the session starts (../desktop/xprism.nix).
  virtualisation.waydroid = {
    enable = true;
    # Its network script wants the old iptables otherwise, and kernel 7.4 has
    # no ip_tables module. By itself it looks for wayland-0, not for WX11.
    package = pkgs.waydroid-nftables.overrideAttrs (old: {
      preFixup = ''
        makeWrapperArgs+=(--set-default WAYLAND_DISPLAY wx11-0)
      '' + old.preFixup;
    });
  };
  environment.systemPackages = [ pkgs.qemu ];
  users.users.${config.nexo.mainUser}.extraGroups = [ "libvirtd" ];

  # Keep libvirt's existing default NAT network and mark it for autostart.
  # Run after the daemon/configuration is ready and before guest restoration.
  systemd.services.libvirt-default-network = {
    description = "Start the default libvirt NAT network";
    wantedBy = [ "multi-user.target" ];
    requires = [ "libvirtd.service" ];
    after = [ "libvirtd.service" "network.target" ];
    before = [ "libvirt-guests.service" ];
    path = [ config.virtualisation.libvirtd.package pkgs.gnugrep ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      TimeoutStartSec = "45s";
    };
    script = ''
      set -eu
      export LC_ALL=C
      virsh_system() { virsh --connect qemu:///system "$@"; }
      networks=$(virsh_system net-list --all --name)
      if ! printf '%s\n' "$networks" | grep -Fxq default; then
        # NixOS ships this template and normally installs it automatically.
        virsh_system net-define ${config.virtualisation.libvirtd.package}/var/lib/libvirt/qemu/networks/default.xml
      fi
      virsh_system net-autostart default
      active=$(virsh_system net-list --name)
      if ! printf '%s\n' "$active" | grep -Fxq default; then
        virsh_system net-start default
      fi
    '';
  };

  # Permit only DNS and DHCP from the default guest bridge, not all host ports.
  networking.firewall.interfaces.virbr0 = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [ 53 67 ];
  };
}
