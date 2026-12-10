{ config, lib, pkgs, ... }:

# Accounts come from hosts/<host>/accounts.json, which `nexo-accounts` (and
# the installer) edit. Passwords are never in the repo: they're set on the
# machine with chpasswd (users stay mutable).
#
#   {
#     "main": "nexoniarz",
#     "autologin": null,
#     "users": {
#       "nexoniarz": { "description": "Nexoniarz", "admin": true, "shell": "zsh",
#                      "apps": "all", "groups": [ "fuse", "i2c", "plugdev" ] },
#       "anna":      { "description": "Anna", "admin": false, "shell": "bash",
#                      "apps": "basic", "groups": [ ] }
#     }
#   }
#
# "main" is the main account (default nexoniarz): always admin, owns the
# personal apps, the only one allowed in over SSH.
# admin  -> wheel (sudo). apps "all" -> the same personal apps as the main account
# (Blender, GIMP, dev tools, games...); "basic" -> only the system-wide ones.
let
  file = config.nexo.hostDir + "/accounts.json";
  data = if builtins.pathExists file then lib.importJSON file else { };
  primary = config.nexo.mainUser;

  defaults = {
    description = "";
    admin = false;
    shell = "zsh";
    apps = "basic";
    groups = [ ];
  };
  # The primary account always exists (other modules hang packages on it).
  accounts =
    { ${primary} = { description = lib.toSentenceCase primary; admin = true; apps = "all"; groups = [ "fuse" "i2c" "plugdev" ]; }; }
    // (data.users or { });
  account = name: defaults // accounts.${name};

  shells = {
    zsh = pkgs.zsh;
    bash = pkgs.bashInteractive;
    fish = pkgs.fish;
  };
  usedShells = lib.unique (map (n: (account n).shell) (lib.attrNames accounts));
  autologin = data.autologin or null;
in
{
  nexo.mainUser = lib.mkIf (data ? main) data.main;

  users.mutableUsers = true;

  users.users = lib.mapAttrs (name: _:
    let a = account name; in {
      isNormalUser = true;
      inherit (a) description;
      shell = shells.${a.shell};
      extraGroups = [ "networkmanager" "video" ]
        ++ lib.optional a.admin "wheel"
        ++ a.groups;
      packages = lib.mkIf (a.apps == "all" && name != primary)
        config.users.users.${primary}.packages;
    }) accounts;

  programs.zsh.enable = true;
  programs.fish.enable = lib.elem "fish" usedShells;

  services.displayManager.autoLogin = lib.mkIf (autologin != null) {
    enable = true;
    user = autologin;
  };

  assertions = [
    {
      assertion = lib.all (n: shells ? ${(account n).shell}) (lib.attrNames accounts);
      message = "accounts.json: shell must be one of ${toString (lib.attrNames shells)}";
    }
    {
      assertion = autologin == null || accounts ? ${autologin};
      message = "accounts.json: autologin user '${toString autologin}' is not an account";
    }
    {
      assertion = (account primary).admin;
      message = "accounts.json: ${primary} must stay an admin";
    }
  ];
}
