# nexo-nixos

One NixOS configuration for all my machines, plus a TUI installer.

| Preset        | Machine                                                   | Display GPU            | Extra                          |
|---------------|-----------------------------------------------------------|------------------------|--------------------------------|
| `nexo-pc`     | Ryzen 7 5700G, B550 AORUS ELITE AX V2                     | Radeon Vega 8 (iGPU)   | RTX 3060 Ti + RTX 3060 offload |
| `nexo-laptop` | ASUS TUF Gaming A15 FA507NU, Ryzen 5 7535HS               | Radeon 680M (iGPU)     | RTX 4050 offload, asusd        |
| `nexo-aio`    | Dell OptiPlex 7470 AIO, i7-9700, 32 GB, 1 TB NVMe         | Intel UHD 630          | thermald, fwupd                |

## What every machine gets (`core/`)

- **Boot:** Limine (Catppuccin Mocha theme), **Secure Boot with the machine's own keys** (sbctl),
  Windows and other OSes in the menu, Plymouth `catppuccin-mocha`, silent boot.
  Optional **LUKS2 + TPM2 unlock** (PCR 7).
- **Kernel/GPU:** the plain NixOS kernel (`linuxPackages_latest`), and **NVIDIA Open from nixpkgs**
  where there is an NVIDIA card. eacnix (the Fedora shim and GRUB, the Bazzite kernel and Fedora-signed NVIDIA) is gone.
- **Desktop:** XPrism (X11), [NDE](https://github.com/Nexoniarz/NexoDesktopEnvironment), NexoLogin, Colloid, Bibata
- PipeWire, Bluetooth, Steam, QEMU/KVM, Flatpak, zram, Btrfs scrubbing, SSH between my machines

## Layout

```text
flake.nix          # nixosConfigurations.<hostname> for every folder in hosts/
install.sh         # the TUI installer (also: nix run .#install)
core/tools/        # nexo-update, nexo-accounts, nexo-secureboot, nexo-detect-os, ...
installer/fun.py   # intro animation, live build screen, Dependency Dash
core/
  options.nix      # nexo.* switches the hosts set
  boot/            # Limine, Secure Boot, TPM, Plymouth, wallpaper
  system/ hardware/ desktop/ apps/ pkgs/ tools/
hosts/
  nexo-pc/  nexo-laptop/  nexo-aio/
    default.nix                 # what makes this machine different
    hardware-configuration.nix  # from nixos-generate-config / the installer
    install.nix                 # written by install.sh: disks, LUKS, stateVersion
    other-systems.json          # written by nexo-detect-os: Limine entries
```

Host switches (`hosts/<name>/default.nix`):

```nix
nexo.graphics.igpu = { vendor = "amd"; pciAddress = "0000:08:00.0"; variableRefresh = true; };
nexo.graphics.nvidia = { enable = true; laptop = false; steamOffload = true; };
nexo.boot.secureBoot = true;               # default
nexo.boot.plymouthTheme = "catppuccin-mocha";  # or an adi1090x one: "rings", "hexagon_dots", ...
nexo.remote.extraHomePorts = [ 11434 ];
```

To add a machine, copy a `hosts/` folder, rename it to the new hostname, and edit it.

## Installing

### Fresh install (NixOS live USB, booted in UEFI mode)

```sh
git clone https://github.com/Nexoniarz/nexo-nixos && cd nexo-nixos
sudo ./install.sh
```

Every screen has **← Back** (Esc works too), and your choices are kept. The last screen is a
summary where you can **change any setting** before anything is written to disk.

1. **Preset**: detected from the hardware (DMI/PCI IDs); you confirm it.
2. **Disk**: every disk is listed with what's on it (Windows, Linux distros by name).
3. **Mode**:
   - `erase`: wipe the whole disk (you have to type `ERASE`)
   - `free`: use the largest free gap; nothing is deleted (shrink Windows in Disk Management first)
   - `replace`: delete an old Linux and keep Windows. Windows partitions are never offered.
     The old distro's boot loader folders on the Windows EFI partition (and their firmware
     entries) can be removed too.
4. **Encryption**: LUKS2 or none.
5. **Accounts**: the main account (`nexoniarz` by default, rename it if you like), its password,
   plus any other accounts (see [Accounts](#accounts)).
6. **Secure Boot**: if the firmware is in Setup Mode, keys can be enrolled right away.

While it builds you get a live screen: a progress bar (packages downloaded/built vs. the
planned total), the current package, the log, and **Dependency Dash**: press **G** and jump
(space/↑) over broken packages, duck (↓) under flying segfaults. The install's progress stays
at the top and it tells you when it's done. High score: `/tmp/nexo-dash.best`.

Layout: a new 2 GiB EFI partition (Limine keeps kernels there; Windows' 100 MB one
is left alone) + Btrfs (`@ @home @nix @log`, zstd) on the rest. Swap is zram.
Other OSes are detected and added to Limine. The repo ends up in `/etc/nixos`.

### Adopt an existing NixOS (the PC and laptop today)

```sh
sudo ./install.sh     # choose "adopt"
```

This moves `/etc/nixos` to `/etc/nixos.bak-<date>`, copies the repo in, takes over
`hardware-configuration.nix` and `stateVersion`, and runs `nixos-rebuild boot --install-bootloader`.
Disks and data are not touched.

> **nexo-pc**: `hosts/nexo-pc/hardware-configuration.nix` is not in the repo yet (the old PC repo
> ignored it). Adopt mode copies it in from the PC's `/etc/nixos`. Until then the `nexo-pc` build stops
> with a message saying so.

After the first boot with Limine, the old eacnix leftovers can go from the ESP:

```sh
sudo rm -rf /boot/EFI/fedora /boot/EFI/nixos-grub     # check `ls /boot/EFI` first
sudo efibootmgr                                       # then: sudo efibootmgr -b XXXX -B  for "NixOS GRUB"/"Fedora"
```

## Secure Boot and TPM

```sh
nexo-secureboot status      # SB state, signed files, TPM, LUKS keyslots
nexo-secureboot firmware    # reboot into UEFI setup
nexo-secureboot enroll      # enroll own + Microsoft + vendor keys, re-sign Limine
nexo-secureboot tpm [--pin] # TPM2 unlock of LUKS (PCR 7), after Secure Boot is ON
nexo-secureboot tpm-remove
```

Order: **firmware → Setup Mode** (clear/delete Secure Boot keys; leave the TPM alone) →
`nexo-secureboot enroll` → reboot → **turn Secure Boot ON** → `nexo-secureboot tpm`.

How it works: sbctl signs Limine's EFI binary with this machine's key. The hash of
`limine.conf` is enrolled into that binary, and the config holds hashes of every
kernel/initrd, so nothing on the ESP can be swapped. Microsoft's keys are enrolled
too, so Windows and GPU option ROMs keep booting. Windows is chainloaded by
Limine, which can make BitLocker ask for its recovery key once (or after
firmware changes). Choosing Windows from the firmware boot menu avoids that.

## Accounts

```sh
nexo-accounts
```

A menu to add, edit and remove accounts on this machine, then rebuild:

- **Admin** (sudo) or **standard**
- **Shell**: zsh, bash or fish
- **Apps**: `all` gives the same personal apps as nexoniarz (Blender, GIMP, dev tools, games…);
  `basic` gives only the system-wide ones
- **Groups**: VMs (libvirtd), DDC brightness (i2c), USB gadgets (plugdev), serial ports (dialout)…
- **Password**, and **autologin** for the machine

The installer uses the same menu. Accounts are stored per machine in
`hosts/<host>/accounts.json`. **Passwords are never written to the repo**: they're set
on the machine (`chpasswd`). When you remove an account, the tool asks whether to delete its home folder too.
The **main account** (`"main"` in `accounts.json`, `nexoniarz` by default) is always an admin,
gets all the personal apps and is the one allowed in over SSH. You choose its name in the installer;
later, "Make this the main account" on another admin moves the role. It can't be removed.

The repo is public, so usernames and full names in `accounts.json` are visible on GitHub.

## Updating

```sh
nexo-update
```

| Choice | What it does |
|---|---|
| **Full update** | gets the latest config from GitHub **and** the newest packages (`nix flake update`), including the newest NDE and novatoolkit and the newest XPrism, WX11, XPrism Control and NexoPass releases; then updates Flatpaks (right away, also with **At next boot**) |
| **Config only** | gets the latest config from GitHub, keeps the same package versions |
| **Apply local** | rebuilds exactly what's in `/etc/nixos` now (after you edited something) |
| **Undo** | goes back to the previous system |

Then you choose **Now** (switch right away), **At next boot** (safest for big updates, e.g. a new
kernel or NVIDIA driver), or **Only build** (build it and see what would change).

Every update first **builds and shows what changes**, with package versions old → new and a note
if the kernel changes. You confirm before anything is applied. If the build fails, nothing changes.
This machine's own files (`hosts/<host>/`) are committed automatically. At the end it offers to
**push** to GitHub so your other machines get the same package versions and machine files.

Without the menu: `nexo-update --full --boot`, `--config --now`, `--local --build`, `--undo`, `-y`.

### On each machine

- **Installed with `install.sh` from a clone:** `/etc/nixos` is already a git clone of this repo
  and belongs to the main account. Just run `nexo-update`.
- **Installed with `nix run`, or an older copy:** run `nexo-update` and pick **Connect**. It links
  `/etc/nixos` to GitHub, keeps this machine's files, and pushes them.
- **To push from a machine**, log in to GitHub once: `gh auth login`.

Usual routine: on one machine, **Full update** then push. On the others, **Config only**: they get
exactly the same package versions from `flake.lock`, so nothing is built twice.

Lower-level: `nexo-rebuild [switch|boot]` rebuilds `/etc/nixos` without touching git.

## Disks

GParted, KDE Partition Manager and GNOME Disks, with the tools for FAT12/16/32, exFAT, NTFS,
ext2/3/4, Btrfs, XFS, F2FS, HFS/HFS+, JFS, NILFS2, UDF, bcachefs, LVM, LUKS and RAID.
(ReiserFS is gone: nixpkgs removed it as unmaintained.)

## Other systems in the boot menu

```sh
nexo-detect-os --print  # what's found; nexo-update refreshes it automatically
```

## Other tools

- `vault-toggle`: mount or unmount the encrypted vault (`VAULT_VOLUME`, `--init`)
- `strip-metadata PATH`: preview/strip media metadata (`--apply`, `--reset-times`)
- `nexo-mouse-battery`: the wireless Logitech mouse's battery. Popups at 20%, 10% and when full
- `nvidia-offload <cmd>`: run on the NVIDIA GPU (PC, laptop). With `steamOffload` (PC), Steam, Prism Launcher,
  osu!lazer, Sober, Cordial, Vinegar, Epic Games and Bottles do this by themselves; add others in `core/apps/games.nix`

## Per-application networking

Run `nexo-app-route` to pick a desktop application and its route. Choices
are saved in your desktop launcher overrides. Fully quit the app and reopen
it from the desktop menu after changing its route. Commands run directly
from a terminal and launchers that execute an app's binary use their own
network settings.

```sh
nexo-app-route list
nexo-app-route proxy-url http://127.0.0.1:8080
nexo-app-route set firefox.desktop proxy
nexo-app-route set firefox.desktop direct
```

Proxy mode passes the HTTP proxy to apps that read the proxy environment.
In Firefox, use **Use system proxy settings**. Direct mode removes the route
override and uses the host's network.

For a VPN used only by selected apps, put your provider's WireGuard file at
`/etc/wireguard/nexo-app-vpn.conf` with root-only permissions. Copy its tunnel
address and DNS settings into your host configuration. These addresses are
examples.

```nix
nexo.appRouting.vpn = {
  enable = true;
  addresses = [ "10.64.0.2/32" ];
  dns = [ "10.64.0.1" ];
};
```

After rebuilding, run `nexo-app-route set firefox.desktop vpn`. Apps left on
Direct, such as Discord or Vesktop, continue to use the host route. The
selected WireGuard peer needs `AllowedIPs = 0.0.0.0/0` for IPv4 and
`::/0` for IPv6 if you configure an IPv6 tunnel address. Leave the system-wide
Mullvad connection disconnected when only selected apps should use the VPN.
The installed Mullvad desktop client also supports excluding individual apps
while its system-wide VPN is connected.
[Mullvad split tunneling](https://mullvad.net/en/help/split-tunneling-with-the-mullvad-app)
