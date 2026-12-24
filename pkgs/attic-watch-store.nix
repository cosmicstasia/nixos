# Background store watcher: uploads new /nix/store paths to Attic without
# blocking Nix builds (replaces the synchronous post-build-hook).
{
  writeShellApplication,
  attic-client,
  coreutils,
}:
writeShellApplication {
  name = "attic-watch-store";
  runtimeInputs = [
    attic-client
    coreutils
  ];
  text = ''
    token_file="/run/secrets/attic_push_token"
    while [ ! -r "$token_file" ]; do
      sleep 30
    done
    config_dir="''${ATTIC_WATCH_STORE_DIR:-/run/attic-watch-store}"
    mkdir -p "$config_dir/attic"
    chmod 700 "$config_dir"
    umask 077
    {
      printf 'default-server = "attic"\n\n'
      printf '[servers.attic]\n'
      printf 'endpoint = "https://attic.brookmimir.com/"\n'
      printf 'token = "%s"\n' "$(tr -d '\r\n' < "$token_file")"
    } > "$config_dir/attic/config.toml"
    chmod 600 "$config_dir/attic/config.toml"
    export XDG_CONFIG_HOME="$config_dir"
    # Keep running across server outages so activation never fails on a 503.
    until attic watch-store -j 1 attic:nix-cache; do
      sleep 30
    done
  '';
}
