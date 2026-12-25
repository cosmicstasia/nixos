# Web app launcher: opens a URL in a frameless Chromium app window with its
# own persistent profile and focuses an existing window instead of duplicating.
# External links from X open in the default browser (Zen) via a small extension
# and native messaging host.
# Usage: webapp <app-id> <url> (app ids end in -webapp so Hyprland rules match).
{ pkgs, lib, ... }:
let
  extensionId = "pdhehmicejdeccchmmdjepchnbbehkim";

  extension = pkgs.runCommand "webapp-extension" { } ''
    mkdir -p $out
    cp ${./webapp-extension}/manifest.json \
      ${./webapp-extension}/content.js \
      ${./webapp-extension}/background.js \
      $out/
  '';

  nativeHostScript = builtins.replaceStrings [ "@XDG_OPEN@" ] [ "${pkgs.xdg-utils}/bin/xdg-open" ] (
    builtins.readFile ./webapp-links-host.py
  );

  nativeHost = pkgs.writeScriptBin "webapp-links-host" (
    "#!${pkgs.python3}/bin/python3\n" + nativeHostScript
  );

  nativeMessagingManifest = pkgs.writeText "dev.dotfiles.webapp_links.json" (
    builtins.toJSON {
      name = "dev.dotfiles.webapp_links";
      description = "Open web app links in the default browser";
      path = "${nativeHost}/bin/webapp-links-host";
      type = "stdio";
      allowed_origins = [ "chrome-extension://${extensionId}/" ];
    }
  );

  launcher = pkgs.writeShellApplication {
    name = "webapp";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.hyprland
      pkgs.jq
    ];
    text = ''
      if [ "$#" -lt 2 ]; then
        echo "usage: webapp <app-id> <url>" >&2
        exit 2
      fi

      app="$1"
      url="$2"
      profile="''${XDG_DATA_HOME:-$HOME/.local/share}/$app"
      mkdir -p "$profile"

      # Focus an existing window for this web app instead of opening a duplicate.
      existing="$(hyprctl clients -j 2>/dev/null \
        | jq -r --arg app "$app" '[.[] | select(.class == $app)][0].address // empty' \
        2>/dev/null || true)"
      if [ -n "$existing" ]; then
        hyprctl dispatch focuswindow "address:$existing" >/dev/null 2>&1 || true
        exit 0
      fi

      exec ${lib.getExe pkgs.chromium} \
        --user-data-dir="$profile" \
        --class="$app" \
        --app="$url" \
        --load-extension=${extension} \
        --no-first-run \
        --no-default-browser-check \
        --disable-session-crashed-bubble \
        --hide-crash-restore-bubble \
        --password-store=gnome-libsecret
    '';
  };
in
pkgs.symlinkJoin {
  name = "webapp";
  paths = [
    launcher
    nativeHost
  ];
  passthru = {
    inherit extension nativeMessagingManifest;
  };
}
