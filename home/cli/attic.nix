# Attic push client. The push token lives encrypted in secrets/attic.yaml,
# exposed by sops-nix at /run/secrets/attic_push_token (Dell host). Activation
# renders the client config so `attic push` works without a manual `attic login`.
{ config, lib, pkgs, ... }:
{
  home.packages = [ pkgs.attic-client ];

  home.activation.atticConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -r /run/secrets/attic_push_token ]; then
      token="$(tr -d '\r\n' < /run/secrets/attic_push_token)"
      if [ -n "$token" ]; then
        run mkdir -p "${config.xdg.configHome}/attic"
        tmp="${config.xdg.configHome}/attic/.config.tmp.$$"
        (
          umask 077
          {
            printf 'default-server = "attic"\n\n'
            printf '[servers.attic]\n'
            printf 'endpoint = "https://attic.brookmimir.com/"\n'
            printf 'token = "%s"\n' "$token"
          } > "$tmp"
        )
        run mv -f "$tmp" "${config.xdg.configHome}/attic/config.toml"
      fi
    fi
  '';
}
