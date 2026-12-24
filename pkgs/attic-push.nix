# Push store paths to the self-hosted Attic cache. Uses the push token from
# sops (/run/secrets/attic_push_token) when present, otherwise the user's
# existing ~/.config/attic/config.toml. Runs as root from the Nix
# post-build-hook, or as the user from the shell.
{
  writeShellApplication,
  attic-client,
  coreutils,
}:
writeShellApplication {
  name = "attic-push";
  runtimeInputs = [
    attic-client
    coreutils
  ];
  text = ''
    token_file="/run/secrets/attic_push_token"
    if [ -r "$token_file" ]; then
      tmp="$(mktemp -d)"
      trap 'rm -rf "$tmp"' EXIT
      mkdir -p "$tmp/attic"
      umask 077
      {
        printf 'default-server = "attic"\n\n'
        printf '[servers.attic]\n'
        printf 'endpoint = "https://attic.brookmimir.com/"\n'
        printf 'token = "%s"\n' "$(tr -d '\r\n' < "$token_file")"
      } > "$tmp/attic/config.toml"
      XDG_CONFIG_HOME="$tmp" attic "$@"
    else
      exec attic "$@"
    fi
  '';
}
