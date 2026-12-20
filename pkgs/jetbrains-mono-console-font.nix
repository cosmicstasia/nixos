# Convert JetBrainsMono Nerd Font Mono (TTF) to a Linux console PSF font
# (10x20 at 16pt) for the virtual TTYs.
{ lib, stdenv, nerd-fonts, otf2bdf, bdf2psf }:
stdenv.mkDerivation {
  pname = "jetbrains-mono-nerd-console-font";
  version = "1.0";

  dontUnpack = true;

  nativeBuildInputs = [
    otf2bdf
    bdf2psf
  ];

  buildPhase = ''
    runHook preBuild
    build="$(pwd)"
    font="${nerd-fonts.jetbrains-mono}/share/fonts/truetype/NerdFonts/JetBrainsMono/JetBrainsMonoNerdFontMono-Regular.ttf"
    # otf2bdf exits non-zero on unsupported glyph warnings despite writing the BDF.
    otf2bdf -r 72 -p 16 -o "$build/jb.bdf" "$font" || true
    test -s "$build/jb.bdf"
    # bdf2psf derives the cell width from AVERAGE_WIDTH/10.
    sed -i 's/^AVERAGE_WIDTH .*/AVERAGE_WIDTH 100/' "$build/jb.bdf"
    cd "${bdf2psf}/share/bdf2psf"
    bdf2psf --fb "$build/jb.bdf" standard.equivalents \
      ascii.set+useful.set+linux.set 512 "$build/JetBrainsMonoNerdFontMono.psf"
    cd "$build"
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 JetBrainsMonoNerdFontMono.psf \
      "$out/share/consolefonts/JetBrainsMonoNerdFontMono.psf"
    runHook postInstall
  '';

  meta = {
    description = "JetBrainsMono Nerd Font Mono console font (PSF)";
    license = lib.licenses.ofl;
    platforms = lib.platforms.linux;
  };
}
