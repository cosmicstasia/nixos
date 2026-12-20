# Reorder the UEFI BootOrder so this machine's Limine entry comes first.
{ writeShellApplication, efibootmgr, gawk, gnugrep, gnused, coreutils }:
writeShellApplication {
  name = "limine-set-primary";
  runtimeInputs = [ efibootmgr gawk gnugrep gnused coreutils ];
  text = ''
    set -euo pipefail
    out="$(efibootmgr 2>/dev/null)" || exit 0

    # Prefer the Limine entry for this NixOS install (BOOTX64.EFI, not another
    # OS's limine_x64.efi entry); fall back to any Limine entry.
    num="$(printf '%s\n' "$out" | awk '
      tolower($0) ~ /^boot[0-9a-f]{4}\*? limine/ && tolower($0) ~ /bootx64\.efi/ {
        print substr($1, 5, 4); exit
      }')"
    if [ -z "$num" ]; then
      num="$(printf '%s\n' "$out" | awk '
        tolower($0) ~ /^boot[0-9a-f]{4}\*? limine/ { print substr($1, 5, 4); exit }')"
    fi
    if [ -z "$num" ]; then
      echo "limine-set-primary: no Limine UEFI entry found" >&2
      exit 0
    fi

    order="$(printf '%s\n' "$out" \
      | sed -n 's/^BootOrder: //p' \
      | tr ',' '\n' \
      | sed 's/[[:space:]]//g' \
      | grep -v "^$num$" \
      | grep -E '^[0-9A-Fa-f]{4}$' \
      | paste -sd, - || true)"

    if [ -n "$order" ]; then
      efibootmgr -o "$num,$order" >/dev/null
    else
      efibootmgr -o "$num" >/dev/null
    fi
    echo "limine-set-primary: Limine ($num) set first in BootOrder"
  '';
}
