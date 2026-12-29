# NexoPass window (https://github.com/Nexoniarz/NexoPass): the program from
# the .deb of its GitHub release, linked to the libraries of nixpkgs. Data
# lives in ~/.local/share/nexopass/ (accounts, site lists, app password).
#
# release.json holds the version and hash; `nexo-update --full` moves it to
# the newest release.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  dpkg,
  cairo,
  curl,
  dbus,
  fontconfig,
  glib,
  libx11,
  libxcursor,
  libxext,
  libxfixes,
  libxi,
  libxinerama,
  libxkbcommon,
  pango,
  wayland,
  zlib,
}:

let
  release = lib.importJSON ./release.json;
in
stdenv.mkDerivation {
  pname = "nexopass-gui";
  inherit (release) version;

  src = fetchurl {
    url = "https://github.com/Nexoniarz/NexoPass/releases/download/v${release.version}/nexopass-gui_${release.version}_amd64.deb";
    inherit (release) hash;
  };

  nativeBuildInputs = [ autoPatchelfHook dpkg ];
  buildInputs = [
    cairo curl dbus fontconfig glib libx11 libxcursor libxext libxfixes libxi
    libxinerama libxkbcommon pango stdenv.cc.cc.lib wayland zlib
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r usr/bin usr/share $out/
    runHook postInstall
  '';

  meta = {
    description = "Passwords made from a master, nothing stored in plain text";
    homepage = "https://github.com/Nexoniarz/NexoPass";
    license = lib.licenses.asl20;
    platforms = [ "x86_64-linux" ];
    mainProgram = "nexopass-gui";
  };
}
