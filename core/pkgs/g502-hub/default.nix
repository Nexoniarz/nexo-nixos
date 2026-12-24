# G502 Hub (https://github.com/Ahmedxsaad/g502-hub): an unofficial G HUB
# alternative for Logitech G502 mice: DPI, buttons, onboard profiles, macros,
# lighting and per-game rules. `g502hub-gui` is the window, `g502hub` the CLI.
# The udev rule in here lets the logged-in user reach the mouse without root
# (services.udev.packages, see ../../hardware/peripherals.nix).
#
# To update: change `version`, empty `hash`, build, and paste the hash Nix prints.
{
  lib,
  python3Packages,
  fetchFromGitHub,
  llvmPackages,
  qt6,
  wrapGAppsNoGuiHook,
  gobject-introspection,
  gst_all_1,
  pipewire,
  pulseaudio,
  libxkbcommon,
}:

python3Packages.buildPythonApplication rec {
  pname = "g502-hub";
  version = "0.10.0";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "Ahmedxsaad";
    repo = "g502-hub";
    tag = "v${version}";
    hash = "sha256-eZObWDoICawbL43fxFN09pH7mxb83WqdQHAgB9JWZlw=";
  };

  postPatch = ''
    # Start at login through PATH: the default writes this build's store path
    # and a bare Python without the dependencies into ~/.config/autostart.
    substituteInPlace g502hub/gui/system.py \
      --replace-fail 'cmd = [sys.executable, "-m", "g502hub.gui", *args]' 'cmd = ["g502hub-gui", *args]' \
      --replace-fail 'if (root / "pyproject.toml").exists():' 'if False:'
    substituteInPlace tests/test_system.py \
      --replace-fail '"g502hub.gui" in text' '"g502hub-gui" in text'
    substituteInPlace g502hub/gui/i18n.py \
      --replace-fail /usr/share/qt6/translations ${qt6.qttranslations}/translations
    substituteInPlace g502hub/keylabels.py \
      --replace-fail 'ctypes.util.find_library("xkbcommon") or "libxkbcommon.so.0"' \
        '"${lib.getLib libxkbcommon}/lib/libxkbcommon.so.0"'
  '';

  build-system = [ python3Packages.setuptools ];

  nativeBuildInputs = [
    qt6.wrapQtAppsHook
    wrapGAppsNoGuiHook
    gobject-introspection
    # For LogitechLed.dll. Unwrapped: the wrapper adds Linux flags.
    llvmPackages.clang-unwrapped
    llvmPackages.llvm
    llvmPackages.lld
  ];

  buildInputs = [
    qt6.qtbase
    qt6.qtsvg
    qt6.qtwayland
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    pipewire # pipewiresrc, for the screen sampler
  ];

  dependencies = with python3Packages; [
    pyside6
    numpy
    pygobject3
    dbus-fast
    evdev
  ];

  # The LIGHTSYNC bridge Proton games load (Windows DLLs, built from source).
  preBuild = ''
    sh bridge/logitechled/build.sh
    test -s g502hub/bridge_bin/x64/LogitechLed.dll
    test -s g502hub/bridge_bin/x86/LogitechLed.dll
  '';

  nativeCheckInputs = [ python3Packages.pytestCheckHook ];
  preCheck = ''
    export HOME=$(mktemp -d) QT_QPA_PLATFORM=offscreen
    # The bridge tests build it as a Linux library, which needs the wrapped clang.
    export PATH=${llvmPackages.clang}/bin:$PATH
    # PySide 6.12 can crash while Python shuts down, after the tests are done.
    # Leave with pytest's own exit status before that; failures still fail.
    cat > conftest.py <<'PY'
    import os, sys
    status = 1
    def pytest_sessionfinish(exitstatus):
        global status
        status = int(exitstatus)
    def pytest_unconfigure():
        sys.stdout.flush()
        sys.stderr.flush()
        os._exit(status)
    PY
    export QT_PLUGIN_PATH=${qt6.qtbase}/${qt6.qtbase.qtPluginPrefix}:${qt6.qtsvg}/${qt6.qtbase.qtPluginPrefix}
  '';

  postInstall = ''
    install -Dm644 udev/70-g502-hub.rules -t $out/lib/udev/rules.d
    install -Dm644 packaging/g502-hub.desktop -t $out/share/applications
  '';

  # One wrapper instead of three. parec feeds the audio visualizer.
  dontWrapQtApps = true;
  dontWrapGApps = true;
  preFixup = ''
    makeWrapperArgs+=(
      "''${qtWrapperArgs[@]}"
      "''${gappsWrapperArgs[@]}"
      --prefix PATH : ${lib.makeBinPath [ pulseaudio ]}
    )
  '';

  meta = {
    description = "Unofficial G HUB alternative for Logitech G502 mice";
    homepage = "https://github.com/Ahmedxsaad/g502-hub";
    license = lib.licenses.gpl3Plus;
    mainProgram = "g502hub-gui";
    platforms = lib.platforms.linux;
  };
}
