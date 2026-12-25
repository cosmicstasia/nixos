{ pkgs, ... }:
# Streams LibreSpeed measurements as newline-delimited JSON events:
# {"event":"phase",...}, {"event":"progress",...}, {"event":"result",...}.
# The CLI replaces this shell so terminating the process stops all traffic.
pkgs.writeShellApplication {
  name = "speedtest-stream";
  runtimeInputs = with pkgs; [
    librespeed-cli
    coreutils
  ];
  text = ''
    export LC_ALL=C
    exec librespeed-cli --json-stream "$@"
  '';
}
