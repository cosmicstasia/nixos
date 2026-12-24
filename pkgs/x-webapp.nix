# X web app: a fullscreen Chromium kiosk window with its own persistent
# profile, opened by the launcher shortcut or SUPER+Shift+X.
{ pkgs, lib, ... }:
pkgs.writeShellApplication {
  name = "x-webapp";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.hyprland
    pkgs.jq
  ];
  text = ''
    profile="''${XDG_DATA_HOME:-$HOME/.local/share}/x-webapp"
    mkdir -p "$profile"

    # Focus an existing X kiosk window instead of opening a duplicate.
    existing="$(hyprctl clients -j 2>/dev/null \
      | jq -r '[.[] | select(.class == "x-webapp")][0].address // empty' \
      2>/dev/null || true)"
    if [ -n "$existing" ]; then
      hyprctl dispatch focuswindow "address:$existing" >/dev/null 2>&1 || true
      exit 0
    fi

    exec ${lib.getExe pkgs.chromium} \
      --user-data-dir="$profile" \
      --kiosk \
      --class=x-webapp \
      --no-first-run \
      --no-default-browser-check \
      --disable-session-crashed-bubble \
      --hide-crash-restore-bubble \
      --password-store=gnome-libsecret \
      https://x.com
  '';
}
