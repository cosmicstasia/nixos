# ArtCraft Launcher: installs, updates and opens the Craft apps (PhotoCraft,
# FilmCraft, ...). Official release binary, patched for NixOS. The launcher
# installs apps as AppImages in ~/Applications, which run through
# `programs.appimage.binfmt` (modules/nixos/workstation.nix).
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  libGL,
  libx11,
  libxcb,
  libxcursor,
  libxi,
  libxkbcommon,
  libxrandr,
  vulkan-loader,
  wayland,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "artcraft-launcher";
  version = "0.21.0";

  src = fetchurl {
    url = "https://github.com/storytold/craft-launcher/releases/download/v${finalAttrs.version}/artcraft-launcher-${finalAttrs.version}-linux-x86_64.tar.gz";
    sha256 = "d9cef6c93b77bafb02ff326ab22d25fb515bf308983ebf2bb3b3c03a4189e774";
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ (lib.getLib stdenv.cc.cc) ];
  # Loaded with dlopen, so autoPatchelf can't discover them.
  runtimeDependencies = [
    libGL
    libx11
    libxcb
    libxcursor
    libxi
    libxkbcommon
    libxrandr
    vulkan-loader
    wayland
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r bin share $out/
    runHook postInstall
  '';

  meta = {
    description = "Install, update and launch the Craft App Suite";
    homepage = "https://github.com/storytold/craft-launcher";
    license = with lib.licenses; [ mit asl20 ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "artcraft-launcher";
  };
})
