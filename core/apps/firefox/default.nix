{ config, pkgs, ... }:

let
  igpu = config.nexo.graphics.igpu;
  # "0000:08:00.0" -> "pci-0000_08_00_0" (Mesa's DRI_PRIME tag)
  primeTag = "pci-" + builtins.replaceStrings [ ":" "." ] [ "_" "_" ] igpu.pciAddress;
  vaDriver = if igpu.vendor == "amd" then "radeonsi" else "iHD";
  vkIcd = "/run/opengl-driver/share/vulkan/icd.d/${if igpu.vendor == "amd" then "radeon" else "intel"}_icd.x86_64.json";
  # Hide Microsoft core fonts from Firefox only.
  firefoxFonts = pkgs.writeText "firefox-fonts.conf" ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <include ignore_missing="no">/etc/fonts/fonts.conf</include>
      <selectfont>
        <rejectfont>
          <glob>${pkgs.corefonts}/*</glob>
        </rejectfont>
      </selectfont>
    </fontconfig>
  '';
in
{
  programs.firefox = {
    enable = true;
    # The wrapper sets FONTCONFIG_FILE when Firefox starts. (overrideAttrs
    # keeps the package overridable, so the autoConfig below still applies.)
    package = pkgs.firefox.overrideAttrs (old: {
      # Keep Firefox on the display GPU (nexo.graphics.igpu), never the NVIDIA dGPU.
      # Select Mesa explicitly to avoid probing NVIDIA's EGL implementation.
      # These settings are local to Firefox and inherited by its child processes.
      makeWrapperArgs = old.makeWrapperArgs ++ [
        "--set" "FONTCONFIG_FILE" "${firefoxFonts}"
        "--unset" "__NV_PRIME_RENDER_OFFLOAD"
        "--unset" "__NV_PRIME_RENDER_OFFLOAD_PROVIDER"
        "--unset" "__VK_LAYER_NV_optimus"
        "--set" "DRI_PRIME" primeTag
        "--set" "__GLX_VENDOR_LIBRARY_NAME" "mesa"
        "--set" "__EGL_VENDOR_LIBRARY_FILENAMES" "/run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json"
        "--set" "MOZ_X11_EGL" "1"
        "--run" ''export MOZ_DRM_DEVICE="$(${pkgs.coreutils}/bin/readlink -f /dev/dri/by-path/pci-${igpu.pciAddress}-render)"''
        "--set" "LIBVA_DRIVER_NAME" vaDriver
        "--unset" "NVD_BACKEND"
        "--unset" "MOZ_DISABLE_RDD_SANDBOX"
        "--unset" "VK_ADD_DRIVER_FILES"
        "--set" "VK_DRIVER_FILES" vkIcd
        "--set" "VK_ICD_FILENAMES" vkIcd
      ];
    });
    # Not locked: values are reapplied on every Firefox start, but can be
    # changed in the UI for the current session. (Read as text: the module
    # doesn't copy autoConfigFiles paths into the store.)
    autoConfig = builtins.readFile ./prefs.js;
  };
}
