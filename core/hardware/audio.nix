{ ... }:

{
  security.rtkit.enable = true;
  services.pulseaudio.enable = false;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;

    # Bluetooth headphones are playback-only (no HSP/HFP), so they never drop
    # to 8/16 kHz mono call mode.
    wireplumber.extraConfig."11-bluetooth-policy" = {
      "wireplumber.settings" = {
        "bluetooth.autoswitch-to-headset-profile" = false;
      };
      "monitor.bluez.properties" = {
        # Only send audio. Allowing a2dp_sink lets headphones that also
        # advertise an A2DP source (Monitor II) connect backwards as a gateway.
        "bluez5.roles" = [ "a2dp_source" ];
      };
    };
  };
}
