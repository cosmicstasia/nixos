#!/usr/bin/env bash
# `upgrade` helper: bump release-pinned flake inputs (Hermes Agent, Strata),
# update all other flake inputs, and switch the current host through nh.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/update-tag-pins.sh
exec nh os switch --update "$PWD" "$@"
