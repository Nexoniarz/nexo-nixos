# Dell OptiPlex 7470 All-in-One — Intel Core i7-9700, Intel UHD 630,
# 32 GB RAM, 1 TB NVMe. Single GPU: the iGPU does everything.
{ lib, ... }:

{
  networking.hostName = "nexo-aio";

  nexo.graphics.igpu = {
    vendor = "intel";
    pciAddress = "0000:00:02.0";  # Intel iGPUs always sit at 00:02.0
  };

  # Coffee Lake: VA-API through iHD (intel-media-driver, see core graphics).
  environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";

  # Intel thermal management and microcode.
  services.thermald.enable = true;
  hardware.cpu.intel.updateMicrocode = true;

  # Firmware updates (Dell publishes UEFI/ME updates on LVFS).
  services.fwupd.enable = true;

  system.stateVersion = lib.mkDefault "26.11";
}
