{ config, lib, pkgs, ... }:

# Limine + Secure Boot with this machine's own keys + TPM2 LUKS unlock +
# Plymouth. Plain NixOS kernel, nixpkgs NVIDIA Open (hardware/nvidia.nix).
#
# How the Secure Boot chain works with Limine: only Limine's EFI binary is
# signed (by sbctl, with keys in /var/lib/sbctl). The BLAKE2 hash of
# limine.conf is enrolled into that signed binary, and limine.conf carries
# the hash of every kernel and initrd. Change any file on the ESP and Limine
# refuses to boot it. The editor is disabled.
let
  cfg = config.nexo.boot;
  mocha = {
    base = "1e1e2e"; mantle = "181825"; crust = "11111b";
    surface0 = "313244"; surface2 = "585b70";
    text = "cdd6f4"; subtext0 = "a6adc8"; overlay1 = "7f849c";
    red = "f38ba8"; green = "a6e3a1"; yellow = "f9e2af"; blue = "89b4fa";
    pink = "f5c2e7"; mauve = "cba6f7"; teal = "94e2d5"; lavender = "b4befe";
  };

  plymouthPackage =
    if cfg.plymouthTheme == "catppuccin-mocha"
    then pkgs.catppuccin-plymouth.override { variant = "mocha"; }
    else pkgs.adi1090x-plymouth-themes.override { selected_themes = [ cfg.plymouthTheme ]; };

  # Chainload entries for Windows and other distributions. `guid()` points
  # Limine at the partition by its GPT PARTUUID, so they work from any ESP.
  otherEntries = lib.concatMapStrings (os: ''
    /${os.name}
        comment: ${os.path}
        protocol: efi
        path: guid(${os.partuuid}):${os.path}
  '') cfg.otherSystems;
in
{
  boot.loader = {
    grub.enable = false;
    systemd-boot.enable = false;
    timeout = 5;
    efi = {
      canTouchEfiVariables = true;
      efiSysMountPoint = "/boot";
    };

    limine = {
      enable = true;
      maxGenerations = 10;

      secureBoot = lib.mkIf cfg.secureBoot {
        enable = true;
        # First bootloader install creates the keys. If the firmware is in
        # Setup Mode right then, they are enrolled too, next to Microsoft's
        # (Windows, GPU option ROMs) and the vendor's own (firmware updates).
        autoGenerateKeys = true;
        autoEnrollKeys.enable = true;
      };

      extraEntries = otherEntries;

      style = {
        wallpapers = [ ./wallpaper.png ];
        wallpaperStyle = "stretched";
        backdrop = mocha.crust;
        interface = {
          branding = "${config.networking.hostName} - NixOS ${config.system.nixos.release}";
          brandingColor = mocha.blue;
          helpColor = mocha.overlay1;
          helpColorBright = mocha.pink;
        };
        graphicalTerminal = {
          palette = lib.concatStringsSep ";" (with mocha; [ crust red green yellow blue mauve teal subtext0 ]);
          brightPalette = lib.concatStringsSep ";" (with mocha; [ surface2 red green yellow lavender pink teal text ]);
          foreground = mocha.text;
          brightForeground = mocha.text;
          # TTRRGGBB: a translucent Mocha panel over the wallpaper.
          background = "40${mocha.base}";
          brightBackground = mocha.surface0;
          margin = 96;
          marginGradient = 24;
        };
      };
    };
  };

  # The Limine menu entries for Windows & co. come from this JSON file.
  # `nexo-detect-os` (and the installer) rewrite it; commit it with git.
  nexo.boot.otherSystems =
    let file = config.nexo.hostDir + "/other-systems.json";
    in lib.mkIf (builtins.pathExists file) (builtins.fromJSON (builtins.readFile file));

  environment.systemPackages = [ pkgs.sbctl pkgs.efibootmgr pkgs.tpm2-tools ];

  # TPM2 unlock of LUKS in the (systemd) initrd.
  boot.initrd.systemd.tpm2.enable = true;
  security.tpm2.enable = true;
  # The user may use the chip through /dev/tpmrm0 (NexoPass locks its masters to it).
  users.users.${config.nexo.mainUser}.extraGroups = [ "tss" ];

  boot.plymouth = {
    enable = true;
    theme = cfg.plymouthTheme;
    themePackages = [ plymouthPackage ];
  };
  # Load the display GPU's driver in the initrd so Plymouth starts at native
  # resolution instead of falling back to the EFI framebuffer.
  boot.initrd.kernelModules = [ (if config.nexo.graphics.igpu.vendor == "amd" then "amdgpu" else "i915") ];

  # Silent, flicker-free boot. Press Esc during the splash to see messages.
  boot.consoleLogLevel = 3;
  boot.kernelParams = [
    "quiet"
    "rd.udev.log_level=3"
    "udev.log_priority=3"
    "rd.systemd.show_status=auto"
    "systemd.gpt_auto=0"
    "acpi_enforce_resources=lax"
  ];

  boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;

  boot.supportedFilesystems = [ "btrfs" "ntfs" "fuse" ];
  programs.fuse.userAllowOther = true;

  # zram instead of disk swap.
  zramSwap.enable = true;
  swapDevices = lib.mkForce [ ];

  services.btrfs.autoScrub = {
    enable = lib.mkDefault (config.fileSystems."/".fsType == "btrfs");
    interval = "monthly";
    fileSystems = [ "/" ];
  };
}
