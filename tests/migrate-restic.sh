#!/usr/bin/env bash
# Exercise the real encryption path without reading host credentials.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp"/{scripts,secrets}
cp scripts/migrate-restic-secrets.sh "$tmp/scripts/"
cd "$tmp"

export SOPS_AGE_KEY_FILE="$tmp/key"
age-keygen -o "$SOPS_AGE_KEY_FILE"
printf 'creation_rules:\n  - path_regex: secrets/nixos.yaml$\n    age: %s\n' \
  "$(age-keygen -y "$SOPS_AGE_KEY_FILE")" > .sops.yaml

cat > sudo <<'SH'
#!/usr/bin/env bash
case "$1:$2" in
  test:-f) exit 0 ;;
  cat:/etc/restic/password) printf 'sample-password'; exit "${FAIL_READ:-0}" ;;
  cat:/etc/restic/env) printf 'KEY=sample-value\nOTHER=2\n' ;;
  *) exit 1 ;;
esac
SH
chmod +x sudo
export PATH="$tmp:$PATH"
bash scripts/migrate-restic-secrets.sh
file=secrets/nixos.yaml
if grep -q 'sample-' "$file"; then
  echo "Migration wrote plaintext" >&2
  exit 1
fi
sops --decrypt --output-type json "$file" | jq -e '
  .restic_password == "sample-password\n" and
  .restic_environment == "KEY=sample-value\nOTHER=2\n"
'
cp "$file" original
if FAIL_READ=1 bash scripts/migrate-restic-secrets.sh; then
  echo "Migration succeeded after a read error" >&2
  exit 1
fi
cmp original "$file"
test "$(find secrets -type f | wc -l)" -eq 1
