#!/usr/bin/env bash
# Encrypt the existing /etc/restic/{env,password} into secrets/nixos.yaml
# (sops-nix, age identity derived from this host's SSH ed25519 key).
set -euo pipefail
cd "$(dirname "$0")/.."

# /etc/restic is root-only (0700), so check readability with sudo, not as the user.
if ! sudo test -f /etc/restic/env || ! sudo test -f /etc/restic/password; then
  echo "Missing /etc/restic/env or /etc/restic/password" >&2
  exit 1
fi

command -v sops >/dev/null || { echo "sops not found in PATH (run 'update' first)" >&2; exit 1; }

umask 077
tmp=$(mktemp secrets/.encrypted.XXXXXXXX)
trap 'rm -f "$tmp"' EXIT

{
  echo "restic_password: |"
  sudo cat /etc/restic/password | awk '{print "  " $0}' || exit 1
  echo "restic_environment: |"
  sudo cat /etc/restic/env | awk '{print "  " $0}' || exit 1
} | sops --encrypt --input-type yaml --output-type yaml \
  --filename-override secrets/nixos.yaml /dev/stdin > "$tmp"
test -s "$tmp"
mv "$tmp" secrets/nixos.yaml
chmod 644 secrets/nixos.yaml
trap - EXIT
echo "Wrote encrypted secrets/nixos.yaml. Commit and push it; then you can remove /etc/restic."
