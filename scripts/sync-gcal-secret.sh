#!/usr/bin/env bash
# Encrypt the local gcalcli OAuth token into secrets/gcalcli-oauth.bin (sops-nix).
# Run after `gcalcli init` whenever you re-authenticate or set up a new account.
set -euo pipefail
cd "$(dirname "$0")/.."

src="${XDG_DATA_HOME:-$HOME/.local/share}/gcalcli/oauth"
if [ ! -s "$src" ]; then
  src="${XDG_CONFIG_HOME:-$HOME/.config}/gcalcli/oauth"
fi
if [ ! -s "$src" ]; then
  echo "gcalcli oauth token not found. Run 'gcalcli init' first." >&2
  exit 1
fi

command -v sops >/dev/null || { echo "sops not found in PATH" >&2; exit 1; }

umask 077
tmp="secrets/.gcalcli-oauth.$$.bin"
trap 'rm -f "$tmp"' EXIT

sops --encrypt --input-type binary --output-type binary \
  --filename-override secrets/gcalcli-oauth.bin "$src" > "$tmp"
mv "$tmp" secrets/gcalcli-oauth.bin
chmod 644 secrets/gcalcli-oauth.bin
trap - EXIT
echo "Encrypted $src -> secrets/gcalcli-oauth.bin"
