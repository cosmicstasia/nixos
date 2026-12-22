#!/usr/bin/env bash
# Run from the flake root. Continue after a failed host for complete CI logs.
set -euo pipefail

hosts=$(nix eval --no-update-lock-file --json .#nixosConfigurations --apply builtins.attrNames)
jq -e 'type == "array" and length > 0 and all(.[]; test("^[A-Za-z0-9_-]+$"))' <<< "$hosts" >/dev/null || {
  echo "Expected at least one valid NixOS host name" >&2
  exit 1
}

status=0
while IFS= read -r host; do
  echo "::group::Evaluate and dry-run $host"
  target=".#nixosConfigurations.$host.config.system.build.toplevel"
  if ! nix eval --no-update-lock-file --show-trace "$target.drvPath" ||
     ! nix build --no-update-lock-file --dry-run --show-trace "$target"; then
    echo "::error::NixOS validation failed for $host" >&2
    status=1
  fi
  echo "::endgroup::"
done < <(jq -r '.[]' <<< "$hosts")
exit "$status"
