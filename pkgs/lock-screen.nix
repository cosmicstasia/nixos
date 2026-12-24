{ pkgs }:
# Launch the Quickshell lock screen once; harmless if it is already up.
pkgs.writeShellScriptBin "lock-screen" ''
  if ${pkgs.procps}/bin/pgrep -f -- '(^|/)(qs|quickshell) --config lock( |$)' >/dev/null 2>&1; then
    exit 0
  fi
  exec ${pkgs.quickshell}/bin/qs --config lock
''
