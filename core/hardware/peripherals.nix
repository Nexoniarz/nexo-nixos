{ pkgs, ... }:

{
  hardware.opentabletdriver.enable = true;
  hardware.uinput.enable = true;
  boot.kernelModules = [ "uinput" ];

  # Logitech G502 mice: DPI, buttons, lighting, macros. The package's udev rule
  # lets the logged-in user configure the mouse. Don't enable ratbagd (Piper)
  # next to it: it overwrites the mouse's G-Shift layer.
  environment.systemPackages = [ pkgs.g502-hub ];
  services.udev.packages = [ pkgs.g502-hub ];

  services.blueman.enable = true;

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Experimental = true;      # Battery level of connected devices
        FastConnectable = true;   # Faster reconnects, more power draw
        # Xbox pads forget the bond when used on another PC or console;
        # let them pair again without "Authentication Failed".
        JustWorksRepairing = "always";
      };
      Policy = {
        AutoEnable = true;
      };
    };
  };
  boot.extraModprobeConfig = ''
    # DualSense/PS4 pads pair over Bluetooth then drop instantly; broken
    # ERTM in many adapters. Disabling it is the standard fix.
    options bluetooth disable_ertm=1
    # The MediaTek MT7961 Bluetooth chip loses its scan for bonded devices
    # when USB autosuspend puts it to sleep, so the Xbox pad (Bluetooth LE)
    # blinks and never reconnects. Keep the chip awake.
    options btusb enable_autosuspend=0
  '';

  # Blog V4 needs the rtlsdrblog fork of librtlsdr, which is what
  # pkgs.rtl-sdr already is here. Also blacklists the DVB-T drivers.
  hardware.rtl-sdr.enable = true;

  # ddcutil for external monitors (DDC/CI); internal panels use the kernel
  # backlight (brightnessctl).
  hardware.i2c.enable = true;

  services.udev.extraRules = ''
    # Allow members of the i2c group to use DDC/CI (ddcutil).
    SUBSYSTEM=="i2c-dev", GROUP="i2c", MODE="0660"
  '';

  services.printing.enable = true;
}
