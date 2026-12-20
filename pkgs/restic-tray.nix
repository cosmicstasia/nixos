# GTK AppIndicator tray app showing Restic backup progress + restore helpers.
{ lib, stdenv, makeWrapper, wrapGAppsHook3, gobject-introspection, python3, gtk3, libappindicator-gtk3, glib, systemd, xdg-utils, coreutils, libnotify }:
let
  python = python3.withPackages (ps: [ ps.pygobject3 ]);
in
stdenv.mkDerivation {
  pname = "restic-tray";
  version = "0.1";

  src = ./restic-tray;

  nativeBuildInputs = [
    makeWrapper
    wrapGAppsHook3
    gobject-introspection
  ];

  buildInputs = [
    gtk3
    libappindicator-gtk3
    glib
  ];

  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin
    install -Dm755 tray.py $out/libexec/restic-tray.py
    runHook postInstall
  '';

  preFixup = ''
    makeWrapper ${python}/bin/python3 $out/bin/restic-tray \
      "''${gappsWrapperArgs[@]}" \
      --add-flags $out/libexec/restic-tray.py \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ gtk3 libappindicator-gtk3 glib ]}" \
      --prefix PATH : "${lib.makeBinPath [ systemd xdg-utils coreutils libnotify ]}"
  '';

  meta = {
    description = "Restic backup tray indicator";
    license = lib.licenses.gpl3Plus;
    platforms = lib.platforms.linux;
  };
}
