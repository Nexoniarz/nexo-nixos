{
  description = "Nexoniarz's NixOS: one config, three machines";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    # XPrism's newest releases. `nexo-update --full` moves these tags to the
    # newest release before `nix flake update`; flake.lock pins what's built.
    xprism = {
      # ?ref=: a nexo-update from before New Year releases leaves this form
      # alone; it would go back to 26.12.07.02.
      url = "github:XPrismOrg/xserver?ref=v26.12.2027";
      flake = false;
    };
    # The desktop. nexo-update moves it to the newest release, or to
    # the newest commit while there are none; flake.lock pins it.
    nde = {
      url = "github:Nexoniarz/NexoDesktopEnvironment";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.novatoolkit.follows = "novatoolkit";
    };
    # The toolkit NDE is made with. An input of its own, so that nexo-update
    # gets its newest commit, not the one NDE's flake.lock happens to name.
    novatoolkit = {
      url = "github:Nexoniarz/novatoolkit";
      flake = false;
    };
    xprism-control = {
      url = "github:XPrismOrg/xprism-control/v26.12.01";
      flake = false;
    };
  };

  outputs = inputs@{ self, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # Every folder in hosts/ with a default.nix is a preset. The flake
      # attribute is the hostname, so `nixos-rebuild switch --flake /etc/nixos`
      # picks the right one by itself.
      hostNames = builtins.filter
        (n: builtins.pathExists (./hosts + "/${n}/default.nix"))
        (builtins.attrNames (nixpkgs.lib.filterAttrs (_: t: t == "directory") (builtins.readDir ./hosts)));

      optional = path: nixpkgs.lib.optional (builtins.pathExists path) path;

      mkHost = name:
        let dir = ./hosts + "/${name}";
        in nixpkgs.lib.nixosSystem {
          specialArgs = { inherit inputs; };
          modules = [
            ./core
            dir
            (if builtins.pathExists (dir + "/hardware-configuration.nix")
             then dir + "/hardware-configuration.nix"
             else ./hosts/placeholder-hardware.nix)
            {
              nexo.hostDir = dir;
              nixpkgs.hostPlatform = system;
              system.configurationRevision = self.rev or self.dirtyRev or null;
            }
          ]
          # Written by install.sh: disks, LUKS and stateVersion of a fresh install.
          ++ optional (dir + "/install.nix");
        };
    in
    {
      nixosConfigurations = nixpkgs.lib.genAttrs hostNames mkHost;

      # `nix run .#install` (as root) from a NixOS live USB.
      apps.${system}.install = {
        type = "app";
        program = toString (pkgs.writeShellScript "nexo-install" ''
          exec ${pkgs.bash}/bin/bash ${self}/install.sh "$@"
        '');
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
