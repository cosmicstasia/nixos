# Tiny GNOME Shell extension that filters the Quickshell launcher out of the
# dash / Dash to Dock (Wayland has no skip-taskbar hint for normal windows).
{ lib, stdenv }:
stdenv.mkDerivation {
  pname = "gnome-shell-extension-quickshell-hide";
  version = "1.0";

  src = ./quickshell-hide;

  installPhase = ''
    runHook preInstall
    ext=quickshell-hide@anastasia.local
    mkdir -p $out/share/gnome-shell/extensions/$ext
    cp metadata.json extension.js $out/share/gnome-shell/extensions/$ext/
    runHook postInstall
  '';

  meta = {
    description = "Hide the Quickshell launcher from the GNOME dash and Dash to Dock";
    license = lib.licenses.gpl3Plus;
    platforms = lib.platforms.linux;
  };
}
