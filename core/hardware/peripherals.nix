{ ... }:

{
  hardware.opentabletdriver.enable = true;
  hardware.uinput.enable = true;
  boot.kernelModules = [ "uinput" ];

  services.blueman.enable = true;

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        FastConnectable = true;   # Faster reconnects, more power draw
        # Xbox pads forget the bond when used on another PC or console;
        # let them pair again without "Authentication Failed".
        JustWorksRepairing = "always";
      };
      Policy = {
        AutoEnable = true;
      };
      # Xbox pads use Bluetooth LE and drop out with BlueZ's own intervals.
      # In units of 1.25 ms: 8.75 to 11.25 ms.
      LE = {
        MinConnectionInterval = 7;
        MaxConnectionInterval = 9;
        ConnectionLatency = 0;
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
