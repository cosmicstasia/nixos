#!/usr/bin/env bash
# `upgrade` helper: bump release-pinned flake inputs (Hermes Agent, Strata),
# update all other flake inputs, and switch the current host through nh.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/update-tag-pins.sh
# The EAC boot entry can stay on its old pins; do not hold up the upgrade.
./scripts/update-eac-pins.sh || echo "warning: EAC pins were not updated" >&2
exec nh os switch --update "$PWD" "$@"
