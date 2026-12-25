# Web app launcher: opens a URL in a frameless Chromium app window with its
# own persistent profile and focuses an existing window instead of duplicating.
# Usage: webapp <app-id> <url> (app ids end in -webapp so Hyprland rules match).
{ pkgs, lib, ... }:
pkgs.writeShellApplication {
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
      --no-first-run \
      --no-default-browser-check \
      --disable-session-crashed-bubble \
      --hide-crash-restore-bubble \
      --password-store=gnome-libsecret
  '';
}
