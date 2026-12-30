{ ... }:

# NexoLogin, NDE's own login manager. It starts the X server (XPrism, see
# xprism.nix) for the login screen, and another one for the session.
#
# If it doesn't come up: a TTY with Ctrl+Alt+F3, or the previous generation in
# Limine, which has LightDM.
{
  services.displayManager.nexo-login.enable = true;
  services.displayManager.defaultSession = "nde";
}
