{ pkgs, ... }:

# Disks: GParted and KDE Partition Manager, with the tools for every
# filesystem they can create or check, and kernel support to mount them.
{
  environment.systemPackages = with pkgs; [
    gparted
    kdePackages.partitionmanager
    gnome-disk-utility   # quick formatting, SMART, disk images

    dosfstools           # FAT12/16/32 (mkfs.fat, fsck.fat, fatlabel)
    mtools               # FAT labels/serials, used by GParted
    exfatprogs           # exFAT
    ntfs3g               # NTFS (mkntfs, ntfsresize, ntfsfix)
    e2fsprogs            # ext2/3/4
    btrfs-progs          # Btrfs
    xfsprogs             # XFS
    f2fs-tools           # F2FS (flash drives, SD cards)
    hfsprogs             # HFS / HFS+ (old Macs, iPods)
    jfsutils             # JFS
    nilfs-utils          # NILFS2
    udftools             # UDF (DVDs, large USB sticks for every OS)
    bcachefs-tools       # bcachefs
    lvm2                 # LVM
    cryptsetup           # LUKS
    mdadm                # software RAID
    parted gptfdisk      # command-line partitioning
    smartmontools nvme-cli
  ];

  # Kernel support so all of them can be mounted (USB sticks, other disks).
  # (bcachefs: tools only — its kernel module lives outside Linux now.)
  boot.supportedFilesystems = [ "vfat" "exfat" "ntfs" "ext4" "btrfs" "xfs" "f2fs" ];

  services.udisks2.enable = true;   # mounting from the file manager
  services.lvm.enable = true;

  # GParted starts itself as root through pkexec, which NixOS no longer makes
  # setuid unless asked to: without this it ends before its window appears.
  security.polkit.enablePkexecWrapper = true;
}
