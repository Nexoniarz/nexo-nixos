{ lib, ... }:

# The switches a host sets in hosts/<name>/default.nix. Everything else in
# core/ is shared by all machines and reads these to adapt.
let
  inherit (lib) mkOption mkEnableOption types;
in
{
  options.nexo = {
    mainUser = mkOption {
      type = types.str;
      default = "nexoniarz";
      description = ''
        The main account: admin, gets the personal apps, SSH between my
        machines. Set by "main" in hosts/<host>/accounts.json.
      '';
    };

    hostDir = mkOption {
      type = types.path;
      description = "This host's folder in the repo (hosts/<name>); set by flake.nix.";
    };

    graphics = {
      igpu = {
        vendor = mkOption {
          type = types.enum [ "amd" "intel" ];
          description = "Vendor of the GPU that drives the displays (XPrism, Firefox, Plymouth).";
        };
        pciAddress = mkOption {
          type = types.str;
          example = "0000:08:00.0";
          description = "PCI address of that GPU (lspci -D). Used to pin Firefox to it.";
        };
        variableRefresh = mkEnableOption "FreeSync/VRR in XPrism's modesetting driver";
        legacyModesetting = mkEnableOption "the non-atomic modesetting path (Option \"Atomic\" \"false\")";
      };

      nvidia = {
        enable = mkEnableOption "NVIDIA dGPU(s) using the nixpkgs NVIDIA Open driver";
        displayBusId = mkOption {
          type = types.nullOr types.str;
          default = null;
          example = "PCI:1:0:0";
          description = "Xorg PCI bus ID of the NVIDIA GPU with display outputs to expose through XPrism.";
        };
        laptop = mkEnableOption "laptop power management for the dGPU (suspend/resume, runtime D3)";
        steamOffload = mkEnableOption "running all of Steam (and its games), the other game launchers and the Roblox clients on the NVIDIA GPU";
        offloadEnv = mkOption {
          type = types.attrsOf types.str;
          internal = true;
          readOnly = true;
          description = "Environment that makes a program render on the NVIDIA GPU.";
          default = {
            __NV_PRIME_RENDER_OFFLOAD = "1";
            __GLX_VENDOR_LIBRARY_NAME = "nvidia";
            __VK_LAYER_NV_optimus = "NVIDIA_only";
            # The optimus layer does not hide the iGPU, and Mesa's device_select
            # layer lists it first. Load only NVIDIA's Vulkan driver instead.
            VK_LOADER_DRIVERS_SELECT = "nvidia_icd*";
          };
        };
      };
    };

    boot = {
      secureBoot = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Sign Limine with this machine's own sbctl keys. Keys are created on the
          first bootloader install; enroll them with `nexo-secureboot enroll`.
        '';
      };
      plymouthTheme = mkOption {
        type = types.str;
        default = "catppuccin-mocha";
        example = "rings";
        description = ''
          Plymouth theme: "catppuccin-mocha", or any adi1090x theme name
          (rings, hexagon_dots, cuts, lone, circle_hud, ...).
        '';
      };
      otherSystems = mkOption {
        type = types.listOf (types.submodule {
          options = {
            name = mkOption { type = types.str; };
            partuuid = mkOption { type = types.str; };
            path = mkOption { type = types.str; };
          };
        });
        default = [ ];
        description = ''
          Other operating systems shown in Limine. Filled from
          hosts/<name>/other-systems.json, which `nexo-detect-os` writes.
        '';
      };
    };

    remote.extraHomePorts = mkOption {
      type = types.listOf types.port;
      default = [ ];
      description = "Extra TCP ports opened to the home network only.";
    };
  };
}
