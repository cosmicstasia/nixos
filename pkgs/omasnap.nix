{ lib, stdenv, fetchFromGitHub, cmake, ninja, pkg-config, wayland-scanner, wayland-protocols, wayland, libdeflate, qt6, kdePackages }:
stdenv.mkDerivation (finalAttrs: {
  pname = "omasnap";
  version = "1.27.0";

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "omasnap";
    rev = "v${finalAttrs.version}";
    hash = "sha256-filquoTe+UG0OrttEuFKhk8AxXJWe11Ju9olR57BYnA=";
  };

  nativeBuildInputs = [
    cmake
    ninja
    pkg-config
    wayland-scanner
    qt6.wrapQtAppsHook
  ];

  buildInputs = [
    qt6.qtbase
    qt6.qtwayland
    kdePackages.layer-shell-qt
    wayland
    wayland-protocols
    libdeflate
  ];

  cmakeFlags = [
    (lib.cmakeFeature "OMASNAP_VERSION" finalAttrs.version)
  ];

  # The smoke suite is not installed, so only build the application target.
  buildFlags = [ "omasnap" ];

  postPatch = ''
    substituteInPlace CMakeLists.txt \
      --replace-fail "/usr/share/wayland-protocols" "${wayland-protocols}/share/wayland-protocols"
    sed -i -E 's#\.local/state/[^/"/]+/current/theme#.local/state/dotfiles/theme#g' src/chrome-theme.cpp
  '';

  meta = {
    description = "Native Wayland screenshot and annotation overlay for Hyprland";
    homepage = "https://github.com/omacom/omasnap";
    license = [ lib.licenses.mit lib.licenses.ofl ];
    platforms = lib.platforms.linux;
    mainProgram = "omasnap";
  };
})
