#!/usr/bin/env bash
# Bump release-pinned flake inputs (Hermes Agent, Strata) to the latest
# stable GitHub release tag, update flake.lock, and show the diff.
#
# Usage: scripts/update-tag-pins.sh [hermes-agent] [strata]
set -euo pipefail
cd "$(dirname "$0")/.."

declare -A repos=(
  [hermes-agent]="NousResearch/hermes-agent"
  [strata]="lgse/strata"
)

if [[ $# -eq 0 ]]; then
  set -- hermes-agent strata
fi

for input in "$@"; do
  repo="${repos[$input]:-}"
  if [[ -z "$repo" ]]; then
    echo "update-tag-pins: unknown input '$input' (expected: hermes-agent, strata)" >&2
    exit 2
  fi

  tag="$(curl -fsSL -o /dev/null -w '%{url_effective}' \
    "https://github.com/$repo/releases/latest" | sed 's#.*/tag/##')"
  if [[ ! "$tag" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "update-tag-pins: could not resolve latest release tag for $repo (got '$tag')" >&2
    exit 1
  fi

  python3 - "$input" "$repo" "$tag" <<'PY'
import re
import sys
from pathlib import Path

input_name, repo, tag = sys.argv[1:4]
path = Path("flake.nix")
text = path.read_text()
pattern = re.compile(r'(url = "github:' + re.escape(repo) + r'/)[^"]+(";)')
new_text, count = pattern.subn(lambda m: m.group(1) + tag + m.group(2), text)
if count != 1:
    raise SystemExit(
        f"update-tag-pins: expected one URL for {input_name} in flake.nix, found {count}"
    )
path.write_text(new_text)
PY

  echo "$input -> $repo@$tag"
  nix flake update "$input"
done

git diff --stat -- flake.nix flake.lock
