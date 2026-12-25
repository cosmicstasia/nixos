{ pkgs, ... }:
# Collector for the Quickshell AI agent usage panel: reads local Claude Code,
# Codex, OpenCode and OpenRouter usage, and probes provider limits only when
# credentials already exist locally. Prints one valid JSON document; never
# prints or stores credential values.
pkgs.writeShellApplication {
  name = "agent-usage";
  runtimeInputs = with pkgs; [
    python3
    cacert
  ];
  text = ''
    export LC_ALL=C
    export SSL_CERT_FILE="${pkgs.cacert}/etc/ssl/certs/ca-certificates.crt"
    exec python3 ${./agent_usage.py} "$@"
  '';
}
