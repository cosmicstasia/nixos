#!/usr/bin/env bash
# Pin the CachyOS-signed EAC boot files and Epic's service in
# pkgs/eac/sources.json. The kernel and NVIDIA modules must match exactly, so
# everything is written together or not at all.
set -euo pipefail
cd "$(dirname "$0")/.."
out=pkgs/eac/sources.json
repo=x86_64/cachyos
epic=https://modules-cdn.eac-prod.on.epicgames.com/service/linux_x64/easyanticheat_eos_setup

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
die() { echo "update-eac-pins: $*" >&2; exit 1; }

curl -fsSL --retry 3 -o "$tmp/db" "https://cdn77.cachyos.org/repo/$repo/cachyos.db"
mkdir "$tmp/pkgs"
tar -xf "$tmp/db" -C "$tmp/pkgs"
curl -fsSL --retry 3 -o "$tmp/service" "$epic"

python3 - "$tmp" "$epic" "$repo" >"$tmp/sources.json" <<'PY'
import hashlib, json, re, sys
from pathlib import Path

tmp, epic, repo = Path(sys.argv[1]), sys.argv[2], sys.argv[3]


def package(name):
    for desc in (tmp / "pkgs").glob(f"{name}-[0-9]*/desc"):
        fields = {}
        for block in desc.read_text().split("\n\n"):
            key, _, value = block.strip().partition("\n")
            fields[key.strip("%")] = value.split("\n")
        if fields["NAME"] == [name]:
            return fields
    raise SystemExit(f"update-eac-pins: {name} is not in the repository")


def pin(fields):
    name = fields["FILENAME"][0]
    return {
        "version": fields["VERSION"][0],
        "sha256": fields["SHA256SUM"][0],
        "urls": [
            f"https://cdn77.cachyos.org/repo/{repo}/{name}",
            f"https://mirror.cachyos.org/repo/{repo}/{name}",
            f"https://archive.cachyos.org/archive/cachyos/{name}",
        ],
    }


kernel = package("linux-cachyos-eac")
headers = package("linux-cachyos-eac-headers")
nvidia = package("linux-cachyos-eac-nvidia-open")
if not kernel["VERSION"] == headers["VERSION"] == nvidia["VERSION"]:
    raise SystemExit("update-eac-pins: kernel and NVIDIA module versions differ; try again later")
driver = next(d.split("=")[1] for d in nvidia["DEPENDS"] if d.startswith("nvidia-utils="))

service = (tmp / "service").read_bytes()
match = re.search(rb"\.note\.eac\.version", service)
if not service.startswith(b"\x7fELF") or not match:
    raise SystemExit("update-eac-pins: Epic's download is not the expected program")
digest = hashlib.sha256(service).hexdigest()
print(json.dumps({
    "kernel": pin(kernel),
    "headers": pin(headers),
    "nvidiaModules": pin(nvidia),
    "nvidiaDriver": {"version": driver, "sha256": ""},
    "systemdBoot": pin(package("systemd-boot-cachyos-signed")),
    "signingKey": pin(package("cachyos-eac-signing-key")),
    "service": {"version": digest[:12], "sha256": digest, "urls": [epic]},
}, indent=2))
PY

driver="$(jq -r .nvidiaDriver.version "$tmp/sources.json")"
[[ $driver =~ ^[0-9.]+$ ]] || die "unexpected NVIDIA version '$driver'"
if [[ -f $out && $(jq -r .nvidiaDriver.version "$out") == "$driver" ]]; then
  hash="$(jq -r .nvidiaDriver.sha256 "$out")"
else
  hash="$(nix store prefetch-file --json \
    "https://download.nvidia.com/XFree86/Linux-x86_64/$driver/NVIDIA-Linux-x86_64-$driver.run" | jq -r .hash)"
fi
jq --arg hash "$hash" '.nvidiaDriver.sha256 = $hash' "$tmp/sources.json" >"$tmp/final.json"
if cmp -s "$tmp/final.json" "$out"; then
  echo "EAC pins are current ($(jq -r .kernel.version "$out"))"
else
  cp "$tmp/final.json" "$out"
  echo "EAC pins -> kernel $(jq -r .kernel.version "$out"), NVIDIA $driver"
fi
