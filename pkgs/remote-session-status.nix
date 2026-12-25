{ pkgs, ... }:
# Prints one peer per active SSH / Tailscale SSH session into this desktop.
# Empty output means no remote session. Established connections to the SSH
# ports catch sshd and tailscale ssh; processes carrying SSH_CONNECTION catch
# sessions whose sockets live in tailscaled's userspace stack, and `who` adds
# any remote pts login we can name.
pkgs.writeShellApplication {
  name = "remote-session-status";
  runtimeInputs = with pkgs; [
    iproute2
    procps
    coreutils
    gawk
    gnugrep
    gnused
  ];
  text = ''
    {
      if command -v ss >/dev/null 2>&1; then
        LC_ALL=C ss -Htn state established '( sport = :22 or sport = :2222 )' 2>/dev/null |
          awk 'NF >= 5 { print $5 }' || true
      fi

      # Remote hosts from login sessions (e.g. "user pts/1 ... (10.0.0.5)").
      if command -v who >/dev/null 2>&1; then
        LC_ALL=C who 2>/dev/null |
          sed -n 's/.*(\([^)]*\)).*/\1/p' || true
      fi

      # Shells of this user that inherited SSH_CONNECTION were started over
      # SSH (including tailscale ssh); only scan shell/sshd processes instead
      # of every process the user owns.
      own_uid=$(id -u)
      if command -v pgrep >/dev/null 2>&1; then
        while IFS= read -r pid; do
          [[ -r /proc/$pid/environ ]] || continue
          tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null |
            awk -F= '$1 == "SSH_CONNECTION" { print $2 }' || true
        done < <(pgrep -u "$own_uid" -x 'sshd|bash|zsh|fish|sh|dash|ksh|nu' 2>/dev/null || true)
      fi
    } |
      awk 'NF > 0 {
        # Client address is the first field; strip a trailing :port or [brackets].
        peer = $1
        sub(/^\[/, "", peer)
        sub(/\]:[0-9]+$/, "", peer)
        sub(/:[0-9]+$/, "", peer)
        if (peer != "" && seen[peer]++ == 0) print peer
      }'
  '';
}
