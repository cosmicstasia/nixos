{ pkgs, ... }:
# IANA timezone offset probe used by the Quickshell world-clock panel.
# Bundles the tzdata database explicitly so zoneinfo never depends on host
# paths; the panel passes only validated zone ids as positional arguments.
pkgs.writeShellApplication {
  name = "world-clock-probe";
  runtimeInputs = with pkgs; [
    python3
    tzdata
  ];
  text = ''
    export LC_ALL=C
    export PYTHONTZPATH="${pkgs.tzdata}/share/zoneinfo"
    exec python3 ${./world_clock.py} "$@"
  '';
}
