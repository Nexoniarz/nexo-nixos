{ pkgs, ... }:

{
  security.polkit.enable = true;

  security.sudo.extraConfig = ''
    Defaults use_pty
    Defaults timestamp_timeout=5
  '';

  programs.firejail.enable = true;

  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
    pinentryPackage = pkgs.pinentry-rofi;
  };

  boot.kernel.sysctl = {
    # Protect privileged file operations in shared writable directories.
    "fs.protected_hardlinks" = 1;
    "fs.protected_symlinks" = 1;
    "fs.protected_fifos" = 2;
    "fs.protected_regular" = 2;
    "kernel.kptr_restrict" = 2;
    "kernel.dmesg_restrict" = 1;
    "net.ipv4.conf.all.rp_filter" = 1;
    "net.ipv4.conf.default.rp_filter" = 1;
    "net.ipv4.conf.all.accept_redirects" = false;
    "net.ipv4.conf.default.accept_redirects" = false;
    "net.ipv6.conf.all.accept_redirects" = false;
    "net.ipv6.conf.default.accept_redirects" = false;
    "net.ipv4.conf.all.send_redirects" = false;
    "net.ipv4.conf.default.send_redirects" = false;
    # Only bites ad-hoc `gdb -p <pid>` on a non-child process.
    "kernel.yama.ptrace_scope" = 1;
    "net.ipv4.tcp_timestamps" = 0;
  };

  # No crash dumps at all. With systemd-coredump off, the kernel's default
  # writes a core.PID file into whatever directory the crashed program ran
  # in (home, Steam, Wine, project folders...). Pipe them to `false` instead,
  # which discards them, and set the core size limit for logins to 0.
  systemd.coredump.enable = false;
  boot.kernel.sysctl."kernel.core_pattern" = "|${pkgs.coreutils}/bin/false";
  security.pam.loginLimits = [
    { domain = "*"; type = "-"; item = "core"; value = "0"; }
  ];
  security.protectKernelImage = true;

  services.geoclue2.enable = false;
}
