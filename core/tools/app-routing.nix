{ config, lib, pkgs, ... }:

let
  cfg = config.nexo.appRouting.vpn;
  namespace = "nexo-app-vpn";
  ip = "${pkgs.iproute2}/bin/ip";
  wg = "${pkgs.wireguard-tools}/bin/wg";
  wgQuick = "${pkgs.wireguard-tools}/bin/wg-quick";
  python = pkgs.python3.withPackages (ps: [ ps.pygobject3 ]);

  # Hide the host nscd socket inside the VPN mount namespace.
  launchInVpn = pkgs.writeShellScript "nexo-app-vpn-launch" ''
    set -eu
    uid=$1
    gid=$2
    shift 2
    if [ -d /run/nscd ]; then
      ${pkgs.util-linux}/bin/mount -t tmpfs -o mode=0755,nosuid,nodev,noexec tmpfs /run/nscd
    fi

    appEnv=()
    while [ "$1" != -- ]; do
      appEnv+=("$1")
      shift
    done
    shift
    exec ${pkgs.util-linux}/bin/setpriv --reuid "$uid" --regid "$gid" --init-groups \
      --no-new-privs --inh-caps=-all --ambient-caps=-all --bounding-set=-all -- \
      ${pkgs.coreutils}/bin/env -i -- "''${appEnv[@]}" \
      ${pkgs.bash}/bin/bash -c 'exec -- "$@"' bash "$@"
  '';

  enterVpn = pkgs.writeShellScript "nexo-app-vpn" ''
    set -eu
    if [[ ! ''${SUDO_UID:-} =~ ^[1-9][0-9]*$ || ! ''${SUDO_GID:-} =~ ^[0-9]+$ ]]; then
      printf '%s\n' 'nexo-app-route: a regular user must launch the application' >&2
      exit 1
    fi
    if [ ! -e /run/${namespace}/ready ]; then
      printf '%s\n' 'nexo-app-route: the VPN namespace is unavailable' >&2
      exit 1
    fi
    exec ${pkgs.coreutils}/bin/env -i ${ip} netns exec ${namespace} \
      ${launchInVpn} "$SUDO_UID" "$SUDO_GID" "$@"
  '';

  appRoute = pkgs.writeShellScriptBin "nexo-app-route" ''
    export PATH="${lib.makeBinPath [ pkgs.gum ]}:$PATH"
    export GI_TYPELIB_PATH="${lib.getLib pkgs.glib}/lib/girepository-1.0''${GI_TYPELIB_PATH:+:$GI_TYPELIB_PATH}"
    export NEXO_APP_ROUTE_VPN="${lib.optionalString cfg.enable (toString enterVpn)}"
    exec ${python}/bin/python3 ${./nexo-app-route.py} "$@"
  '';
in
{
  options.nexo.appRouting.vpn = {
    enable = lib.mkEnableOption "the per-application WireGuard network namespace";
    configFile = lib.mkOption {
      type = lib.types.str;
      default = "/etc/wireguard/nexo-app-vpn.conf";
      description = "Absolute path to a root-readable WireGuard .conf file.";
    };
    addresses = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[0-9a-fA-F.:]+/[0-9]+");
      default = [ ];
      description = "IPv4 or IPv6 addresses with prefixes assigned to the application's tunnel.";
    };
    dns = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[0-9a-fA-F.:]+");
      default = [ ];
      description = "DNS server addresses reachable through the application tunnel.";
    };
  };

  config = lib.mkMerge [
    { environment.systemPackages = [ appRoute ]; }
    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = lib.hasPrefix "/" cfg.configFile && cfg.addresses != [ ] && cfg.dns != [ ];
          message = "nexo.appRouting.vpn requires an absolute configFile, tunnel addresses and DNS servers.";
        }
      ];

      environment.etc."netns/${namespace}/resolv.conf".text =
        lib.concatMapStrings (address: "nameserver ${address}\n") cfg.dns;
      environment.etc."netns/${namespace}/nsswitch.conf".text =
        lib.concatMapStringsSep "\n"
          (line: if lib.hasPrefix "hosts:" line then "hosts: files dns" else line)
          (lib.splitString "\n" config.environment.etc."nsswitch.conf".text);

      security.sudo.extraRules = lib.mkAfter [
        {
          users = [ config.nexo.mainUser ];
          runAs = "root";
          commands = [ { command = toString enterVpn; options = [ "NOPASSWD" "NOSETENV" ]; } ];
        }
      ];

      systemd.services.nexo-app-vpn = {
        description = "WireGuard tunnel for selected desktop applications";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          RuntimeDirectory = namespace;
          RuntimeDirectoryMode = "0700";
          Restart = "on-failure";
          RestartSec = "5s";
        };
        environment.WG_ENDPOINT_RESOLUTION_RETRIES = "0";
        script = ''
          cd "$RUNTIME_DIRECTORY"
          ${ip} netns add ${namespace}
          touch namespace-created
          ${ip} link add ${namespace} type wireguard
          touch host-interface-created
          tunnelConfig=$(${wgQuick} strip ${lib.escapeShellArg cfg.configFile})
          ${wg} setconf ${namespace} /dev/stdin <<< "$tunnelConfig"
          unset tunnelConfig
          ${ip} link set ${namespace} netns ${namespace}
          rm host-interface-created
          ${ip} -n ${namespace} link set lo up
          ${lib.concatMapStringsSep "\n" (address: ''
            ${ip} -n ${namespace} address add ${lib.escapeShellArg address} dev ${namespace}
          '') cfg.addresses}
          ${ip} -n ${namespace} link set ${namespace} up
          ${lib.optionalString (lib.any (address: !lib.hasInfix ":" address) cfg.addresses) ''
            ${ip} -n ${namespace} -4 route add default dev ${namespace}
          ''}
          ${lib.optionalString (lib.any (lib.hasInfix ":") cfg.addresses) ''
            ${ip} -n ${namespace} -6 route add default dev ${namespace}
          ''}
          touch ready
        '';
        postStop = ''
          cd "$RUNTIME_DIRECTORY"
          rm -f ready
          if [ -e host-interface-created ]; then
            ${ip} link del ${namespace} || true
          fi
          if [ -e namespace-created ]; then
            ${ip} -n ${namespace} link del ${namespace} || true
            ${ip} netns del ${namespace}
          fi
        '';
      };
    })
  ];
}
