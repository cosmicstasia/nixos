{ lib, fetchurl, appimageTools, symlinkJoin }:
let
  pname = "hermes-desktop";
  version = "1.0.8";
  src = fetchurl {
    url = "https://hermes-assets.nousresearch.com/releases/tag/rc.1-v1.0.8/HermesBundled-${version}-linux-x86_64.AppImage";
    hash = "sha256-GPwwDhj+7xYwWtUgO40Df3BzMRyiFQYPuKcdPwKJt/A=";
  };
  appimageContents = appimageTools.extract { inherit pname version src; };
  app = appimageTools.wrapType2 {
    inherit pname version src;
    meta = {
      description = "Native desktop shell for Hermes Agent";
      homepage = "https://github.com/NousResearch/hermes-agent";
      license = lib.licenses.mit;
      platforms = [ "x86_64-linux" ];
      mainProgram = "hermes-desktop";
    };
  };
in
symlinkJoin {
  name = "${pname}-${version}";
  paths = [ app ];
  postBuild = ''
    mkdir -p $out/share/applications $out/share/icons/hicolor/512x512/apps
    substitute ${appimageContents}/com.nousresearch.hermes-bundled.desktop \
      $out/share/applications/hermes-desktop.desktop \
      --replace-fail 'Name=Hermes Agent' 'Name=Hermes Desktop' \
      --replace-fail 'Exec=AppRun %U' 'Exec=hermes-desktop %U' \
      --replace-fail 'Icon=Hermes Agent' 'Icon=hermes-agent'
    install -m 0644 '${appimageContents}/Hermes Agent.png' \
      $out/share/icons/hicolor/512x512/apps/hermes-agent.png
  '';
  meta = app.meta // {
    mainProgram = "hermes-desktop";
  };
}
