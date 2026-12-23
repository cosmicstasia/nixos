#!/usr/bin/env bash
# Encrypt the Attic push token (read from stdin) into secrets/attic.yaml
# using the same sops age recipient as the Restic secrets in secrets/nixos.yaml.
set -euo pipefail
cd "$(dirname "$0")/.."

token="$(tr -d '\r\n' | tr -d '[:space:]')"
if [[ -z "$token" ]]; then
  echo "encrypt-attic-token: no token on stdin" >&2
  exit 1
fi
if [[ ! "$token" =~ ^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$ ]]; then
  echo "encrypt-attic-token: input is not a JWT" >&2
  exit 1
fi

umask 077
tmp=$(mktemp secrets/.attic.tmp.XXXXXXXX)
trap 'rm -f "$tmp"' EXIT

printf 'attic_push_token: |\n  %s\n' "$token" |
  sops --encrypt --input-type yaml --output-type yaml \
    --filename-override secrets/attic.yaml /dev/stdin > "$tmp"

test -s "$tmp"
mv "$tmp" secrets/attic.yaml
chmod 0644 secrets/attic.yaml
trap - EXIT
echo "Wrote encrypted secrets/attic.yaml"
