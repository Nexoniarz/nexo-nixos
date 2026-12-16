# NexoPass window (https://github.com/Nexoniarz/NexoPass), fetched from its
# GitHub release and run with Java 17. Data lives in
# ~/.local/share/nexopass/ (accounts, site lists, app password).
#
# release.json holds the version and hash; `nexo-update --full` moves it to
# the newest release.
{
  lib,
  runCommand,
  fetchurl,
  makeWrapper,
  makeDesktopItem,
  jdk17,
  libGL,
  libx11,
  libxext,
  libxrender,
  libxtst,
  libxi,
  libxrandr,
  libxcursor,
  fontconfig,
  freetype,
}:

let
  release = lib.importJSON ./release.json;
  inherit (release) version;

  jar = fetchurl {
    url = "https://github.com/Nexoniarz/NexoPass/releases/download/v${version}/NexoPass-${version}-linux.jar";
    inherit (release) hash;
  };

  libs = [ libGL libx11 libxext libxrender libxtst libxi libxrandr libxcursor fontconfig freetype ];

  desktopItem = makeDesktopItem {
    name = "nexopass";
    desktopName = "NexoPass";
    comment = "Passwords derived from a master";
    exec = "nexopass-gui";
    icon = "nexopass";
    categories = [ "Utility" "Security" ];
  };
in
runCommand "nexopass-gui-${version}" {
  nativeBuildInputs = [ makeWrapper ];
  meta.mainProgram = "nexopass-gui";
} ''
  makeWrapper ${jdk17}/bin/java $out/bin/nexopass-gui \
    --add-flags "-Xmx1g -jar ${jar}" \
    --prefix LD_LIBRARY_PATH : /run/opengl-driver/lib:${lib.makeLibraryPath libs}
  install -Dm644 ${./nexopass.png} $out/share/icons/hicolor/512x512/apps/nexopass.png
  install -Dm644 ${desktopItem}/share/applications/nexopass.desktop $out/share/applications/nexopass.desktop
''
