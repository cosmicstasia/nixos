#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

usage() {
  cat <<'HELP'
Usage: ./install.sh [HOST] [--boot | --install ROOT] [--dry-run] [--yes]
       ./install.sh --list

Default: switch the running NixOS system using its short hostname.
  --boot          Activate on next boot instead of switching immediately
  --install ROOT  Install to an already mounted target (usually /mnt)
  --dry-run       Validate mounts and preview the build without activation
  --yes           Skip the deployment confirmation (not password prompts)
  --list          List the hosts exported by this flake
  -h, --help      Show this help
Only placeholder hardware files are generated. No disks are formatted.
The installer adds the target host's SSH-derived age recipient to .sops.yaml
and updates secrets/attic.yaml (needs sops, ssh-to-age, and an age key that can
decrypt it; set SOPS_AGE_KEY_FILE on a fresh non-Dell install).
HELP
}

die() { echo "install: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null || die "Missing command: $1"; }
mode=switch
root=/
host=
preview=false
yes=false
list=false
while (( $# )); do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --list) list=true ;;
    --dry-run) preview=true ;;
    --yes) yes=true ;;
    --boot|--install)
      [[ $mode == switch ]] || die "Choose one deployment mode"
      if [[ $1 == --install ]]; then
        shift
        [[ ${1:-} == /* ]] || die "--install requires an absolute mount path"
        root=$(realpath -e -- "$1")
        [[ ! $root -ef / ]] || die "Refusing to install over /"
        mode=install
      else
        mode=boot
      fi ;;
    -*) die "Unknown option: $1" ;;
    *) [[ -z $host ]] || die "Specify only one host"; host=$1 ;;
  esac
  shift
done

need nix
nx() { nix --extra-experimental-features 'nix-command flakes' "$@"; }
hosts=$(nx eval --no-update-lock-file --raw .#nixosConfigurations \
  --apply 'hosts: builtins.concatStringsSep "\n" (builtins.attrNames hosts)')
[[ -n $hosts ]] || die "No hosts in this flake"
if $list; then printf '%s\n' "$hosts"; exit 0; fi
if [[ -z $host ]]; then
  [[ $mode != install ]] || die "Specify a host for a fresh install: $hosts"
  host=$(uname -n)
  host=${host%%.*}
fi
if [[ ! $host =~ ^[a-zA-Z0-9_-]+$ ]] || ! grep -Fxq -- "$host" <<< "$hosts"; then
  die "Unknown host '$host'. Available hosts: $hosts"
fi

need findmnt
need git
need sops
need ssh-to-age
priv=()
if (( EUID != 0 )); then need sudo; priv=(sudo); fi
base=${root%/}
if [[ $mode == install ]]; then
  need nixos-install
  need nixos-enter
else
  need nixos-rebuild
fi
findmnt -rnM "$root" >/dev/null || die "$root is not a mount point"
findmnt -rnM "$base/boot" -t vfat >/dev/null || die "Mount the EFI partition at $base/boot"
if [[ $host == nixos ]]; then
  "${priv[@]}" test -s "$base/etc/ssh/ssh_host_ed25519_key" ||
    die "Restore the Dell's SOPS SSH host key at $base/etc/ssh/ssh_host_ed25519_key first"
fi

hardware="hosts/$host/hardware-configuration.nix"
git ls-files --error-unmatch -- "$hardware" >/dev/null ||
  die "Track $hardware in Git so the flake can read it"
[[ -f $hardware && ! -L $hardware ]] || die "Expected a hardware file at $hardware"
generated=false
backup=
sops_backup=
sops_pending=false
cleanup() {
  if [[ -n $backup ]]; then
    rm -f -- "$backup.new"
    if $generated; then mv -f -- "$backup" "$hardware"; else rm -f -- "$backup"; fi
  fi
  if [[ -n $sops_backup ]]; then
    if $sops_pending; then
      cp -p -- "$sops_backup/sops.yaml" .sops.yaml
      cp -p -- "$sops_backup/attic.yaml" secrets/attic.yaml
    fi
    rm -rf -- "$sops_backup"
  fi
}
trap cleanup EXIT

# Add the target host's SSH-derived age recipient to the Attic SOPS rule and
# re-encrypt secrets/attic.yaml for it. Needs an age key that can decrypt the
# existing secret (SOPS_AGE_KEY_FILE/SOPS_AGE_KEY, or the host key).
prepare_host_sops() {
  local host_key="$1/etc/ssh/ssh_host_ed25519_key"
  local age_recipient age_key_file=""
  if [[ ! -s "${host_key}.pub" ]]; then
    if [[ $mode == install && $host != nixos ]]; then
      need ssh-keygen
      "${priv[@]}" mkdir -p "$1/etc/ssh"
      "${priv[@]}" ssh-keygen -q -t ed25519 -N "" -C "root@$host" -f "$host_key"
    else
      die "Missing SSH host public key at ${host_key}.pub"
    fi
  fi
  age_recipient=$(ssh-to-age -i "${host_key}.pub")
  [[ $age_recipient == age1* ]] || die "Could not derive an age recipient for $host"
  [[ -f .sops.yaml && -f secrets/attic.yaml ]] || die "Missing .sops.yaml or secrets/attic.yaml"

  local add_rule=false update_secret=false
  grep -qF -- "$age_recipient" .sops.yaml || add_rule=true
  grep -qF -- "recipient: $age_recipient" secrets/attic.yaml || update_secret=true
  if ! $add_rule && ! $update_secret; then
    return 0
  fi

  sops_backup=$(mktemp -d)
  cp -p -- .sops.yaml "$sops_backup/sops.yaml"
  cp -p -- secrets/attic.yaml "$sops_backup/attic.yaml"
  sops_pending=true

  if $add_rule; then
    local rule_line age_line
    rule_line=$(grep -nF -- 'path_regex: secrets/attic\.yaml$' .sops.yaml | head -1 | cut -d: -f1)
    [[ -n $rule_line ]] || die "No attic creation rule in .sops.yaml"
    age_line=$(awk -v start="$rule_line" 'NR > start && /^[[:space:]]+age:[[:space:]]*$/ { print NR; exit }' .sops.yaml)
    [[ -n $age_line ]] || die "The attic rule in .sops.yaml has no age list"
    sed -i "${age_line}a\      - $age_recipient" .sops.yaml
  fi

  if $update_secret; then
    if [[ -z "${SOPS_AGE_KEY:-}" && -z "${SOPS_AGE_KEY_FILE:-}" ]]; then
      age_key_file=$(mktemp)
      if ! "${priv[@]}" ssh-to-age -private-key -i "$host_key" > "$age_key_file" 2>/dev/null || [[ ! -s $age_key_file ]]; then
        rm -f "$age_key_file"
        cp -p -- "$sops_backup/attic.yaml" secrets/attic.yaml
        rm -rf -- "$sops_backup"
        sops_backup=
        sops_pending=false
        die "Added $age_recipient to .sops.yaml, but cannot derive an age identity to re-encrypt secrets/attic.yaml. Re-run with SOPS_AGE_KEY_FILE pointing at an existing age key, or run 'sops updatekeys --yes secrets/attic.yaml' on a machine that can decrypt it (e.g. the Dell)."
      fi
      chmod 600 "$age_key_file"
    fi
    if ! (
      if [[ -n $age_key_file ]]; then export SOPS_AGE_KEY_FILE="$age_key_file"; fi
      sops updatekeys --yes secrets/attic.yaml
    ); then
      rm -f "$age_key_file"
      cp -p -- "$sops_backup/attic.yaml" secrets/attic.yaml
      rm -rf -- "$sops_backup"
      sops_backup=
      sops_pending=false
      die "Added $age_recipient to .sops.yaml, but could not re-encrypt secrets/attic.yaml. Run 'sops updatekeys --yes secrets/attic.yaml' on a machine that can decrypt it (or re-run with SOPS_AGE_KEY_FILE), then retry."
    fi
    rm -f "$age_key_file"
  fi

  sops_pending=false
  rm -rf -- "$sops_backup"
  sops_backup=
  echo "Added $host's age recipient to .sops.yaml and updated secrets/attic.yaml; review and commit both files."
}
if grep -q '^# PLACEHOLDER' "$hardware"; then
  need nixos-generate-config
  if ! git diff --quiet -- "$hardware" || ! git diff --cached --quiet --diff-filter=M -- "$hardware"; then
    die "Refusing to replace an edited placeholder"
  fi
  backup=$(mktemp "$hardware.XXXXXX")
  cp -p -- "$hardware" "$backup"
  args=(--show-hardware-config)
  if [[ $mode == install ]]; then args+=(--root "$root"); fi
  "${priv[@]}" nixos-generate-config "${args[@]}" > "$backup.new"
  [[ -s $backup.new ]] || die "Empty hardware configuration"
  generated=true
  mv -- "$backup.new" "$hardware"
fi

# Resolve the Git flake once as the invoking user. Root deploys the same
# immutable source that passed preflight, without needing Git credentials.
source_path=$(nx eval --impure --raw --expr '(builtins.getFlake (toString ./.)).outPath')
flake="path:$source_path"
config="$flake#nixosConfigurations.$host.config"
# The interpolations below belong to Nix.
# shellcheck disable=SC2016
mounts=$(nx eval --no-update-lock-file --raw "$config.fileSystems" --apply '
  fs: builtins.concatStringsSep "\n" (builtins.map (m:
    let f = fs.${m}; sub = builtins.filter (o: builtins.match "subvol=.*" o != null) f.options;
    in "${m} ${f.device} ${f.fsType} " + builtins.concatStringsSep "" sub
  ) (builtins.filter (m: builtins.match "/dev/.*" fs.${m}.device != null) (builtins.attrNames fs)))')
for required in / /boot; do
  grep -q "^$required " <<< "$mounts" || die "Expected a local device for $required"
done
while read -r mount device type subvol; do
  target="$base$mount"
  actual=$(findmnt -rnM "$target" -o SOURCE --nofsroot) || die "Mount $device at $target"
  [[ $actual -ef $device ]] || die "$target uses $actual, expected $device for $host"
  [[ $(findmnt -rnM "$target" -o FSTYPE) == "$type" ]] || die "Expected $type at $target"
  if [[ -n $subvol ]]; then
    expected=${subvol#subvol=}
    [[ $(findmnt -rnM "$target" -o FSROOT) == "/${expected#/}" ]] || die "Expected $subvol at $target"
  fi
done <<< "$mounts"

printf 'Host: %s\nAction: %s\nTarget: %s\n' "$host" "$mode" "$root"
nx build --no-update-lock-file --dry-run "$config.system.build.toplevel"
if $preview; then exit 0; fi
if ! $yes; then
  read -r -p "Deploy $host to $root? [y/N] " answer || exit 1
  [[ $answer == [yY] || $answer == [yY][eE][sS] ]] || die "Cancelled"
fi
if $generated; then
  generated=false
  echo "Keeping generated $hardware. Review and commit it for future deployments."
fi
prepare_host_sops "$base"
# The SOPS files may have changed (new recipient); snapshot the updated flake.
source_path=$(nx eval --impure --raw --expr '(builtins.getFlake (toString ./.)).outPath')
flake="path:$source_path"
if [[ $mode == install ]]; then
  "${priv[@]}" nixos-install --root "$root" --flake "$flake#$host"
  echo "Set the password for the desktop account."
  "${priv[@]}" nixos-enter --root "$root" -c '/nix/var/nix/profiles/system/sw/bin/passwd anastasia'
else
  "${priv[@]}" nixos-rebuild "$mode" --flake "$flake#$host"
fi
