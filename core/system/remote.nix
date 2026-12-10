{ config, lib, ... }:

# My machines working together at home: SSH (keys only) and ZeroVRAM's zvm_node (port 8080),
# reachable from the home network only — not from other networks a laptop joins.
# Hosts add ports with nexo.remote.extraHomePorts.
let
  homeLan = "192.168.1.0/24";
  homePorts = [ 22 8080 ] ++ config.nexo.remote.extraHomePorts;  # SSH, zvm_node, ...
  rule = op: port: "iptables ${op} nixos-fw -p tcp -s ${homeLan} --dport ${toString port} -j nixos-fw-accept";

  # Each machine's SSH key (ssh-keygen -t ed25519, then ~/.ssh/id_ed25519.pub).
  # Every machine accepts the keys of the others.
  machineKeys = {
    nexo-pc = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAPXDmX7gYH0A2zez4f1F63kjAI8t7iyte+gXmyI4wtz nexoniarz@nexo-pc";
    # nexo-laptop = "ssh-ed25519 ... nexoniarz@nexo-laptop";
    # nexo-aio = "ssh-ed25519 ... nexoniarz@nexo-aio";
  };
in
{
  # Fixed names for the machines (their addresses are reserved in the router). The router's own
  # *.lan names don't resolve here: DNS goes over TLS to public resolvers (networking.nix).
  networking.hosts = {
    "192.168.1.225" = [ "nexo-pc" ];
    "192.168.1.197" = [ "nexo-laptop" ];
    # "192.168.1.x" = [ "nexo-aio" ];  # once its address is reserved
  };

  services.openssh = {
    enable = true;
    openFirewall = false;  # opened below for the home network only
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      AllowUsers = [ config.nexo.mainUser ];
    };
  };

  users.users.${config.nexo.mainUser}.openssh.authorizedKeys.keys =
    lib.attrValues (removeAttrs machineKeys [ config.networking.hostName ]);

  # Inserted at the top of the firewall chain (rules appended at the end would come after its
  # final reject); removed again when the firewall stops or reloads.
  networking.firewall.extraCommands = lib.concatMapStringsSep "\n" (rule "-I") homePorts;
  networking.firewall.extraStopCommands = lib.concatMapStringsSep "\n" (p: "${rule "-D" p} || true") homePorts;
}
