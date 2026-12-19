# Gradia Capture (gradia-integration@alexandervanhee.github.io): enhances the
# GNOME screenshot UI with annotation tools. Not packaged in nixpkgs; adapted
# to drive the nixpkgs `gradia` app instead of the Flathub build.
{
  lib,
  stdenv,
  fetchFromGitHub,
  glib,
  gradia,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "gnome-shell-extension-gradia-capture";
  version = "unstable-2026-12-19";

  src = fetchFromGitHub {
    owner = "AlexanderVanhee";
    repo = "gradia-capture";
    rev = "0b7e47e1e5c1e68e234e4d2d24b307e1da1d18a9";
    hash = "sha256-ZpJTf6gfepiC0kXUWfjB73iWLRuiQtRBq4kFzk0N6Ss=";
  };

  nativeBuildInputs = [ glib ];

  postPatch = ''
    gradiaBin=${lib.getExe gradia}
    substituteInPlace src/gradiaIntegration.js \
      --replace-fail "return !!appInfo.get_string('X-Flatpak');" "return true;" \
      --replace-fail "['gio', 'launch', appInfo.get_filename(), file.get_uri()]" "['$gradiaBin', file.get_uri()]" \
      --replace-fail "['flatpak', 'run', GRADIA_FLATPAK_ID," "['$gradiaBin',"
  '';

  buildPhase = ''
    runHook preBuild
    ext=gradia-integration@alexandervanhee.github.io
    mkdir -p build/$ext/schemas
    cp -r src/. build/$ext/
    cp -r icons build/$ext/
    cp LICENSE README.md build/$ext/
    cp schemas/org.gnome.shell.extensions.gradia-companion.gschema.xml build/$ext/schemas/
    glib-compile-schemas --strict build/$ext/schemas
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gnome-shell/extensions
    cp -r build/gradia-integration@alexandervanhee.github.io $out/share/gnome-shell/extensions/
    runHook postInstall
  '';

  passthru.extensionUuid = "gradia-integration@alexandervanhee.github.io";

  meta = {
    description = "Gradia Capture: annotation tools for the GNOME screenshot UI";
    homepage = "https://github.com/AlexanderVanhee/gradia-capture";
    license = lib.licenses.gpl3Plus;
    platforms = lib.platforms.linux;
  };
})
