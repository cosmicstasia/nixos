{ pkgs, ... }:
# Backend for the Quickshell Time Machine widget: reads backup status from
# systemd/journal and browses/restores from the read-only restic snapshot mount.
pkgs.writeShellApplication {
  name = "restic-time-machine";
  runtimeInputs = with pkgs; [
    python3
    coreutils
    systemd
    libnotify
    xdg-utils
  ];
  text = ''
    export LC_ALL=C
    exec python3 ${./restic_time_machine.py} "$@"
  '';
}
