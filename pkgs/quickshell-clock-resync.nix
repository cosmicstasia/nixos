{ pkgs }:
# Ask the running desktop shell to re-read the wall clock and re-arm its next
# minute tick. Missing/stopped shell is a successful no-op.
pkgs.writeShellApplication {
  name = "quickshell-clock-resync";
  runtimeInputs = [ pkgs.quickshell ];
  text = ''
    qs -c main ipc call clock resync >/dev/null 2>&1 || true
  '';
}
