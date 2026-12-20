# Reorder the UEFI BootOrder so the Limine entry comes first.
{ writeShellApplication, efibootmgr, gawk, gnugrep, gnused, coreutils }:
writeShellApplication {
  name = "limine-set-primary";
  runtimeInputs = [ efibootmgr gawk gnugrep gnused coreutils ];
  text = ''
    set -euo pipefail
    out="$(efibootmgr 2>/dev/null)" || exit 0
    num="$(printf '%s\n' "$out" | awk '/^Boot[0-9A-Fa-f]{4}\*? Limine/{print substr($1,5,4); exit}')"
    if [ -z "''${num:-}" ]; then
      echo "limine-set-primary: no Limine UEFI entry found" >&2
      exit 0
    fi
    order="$(printf '%s\n' "$out" \
      | sed -n 's/^BootOrder: //p' \
      | tr ',' '\n' \
      | tr -d '[:space:]' \
      | grep -v "^$num$" \
      | paste -sd, - || true)"
    if [ -n "$order" ]; then
      efibootmgr -o "$num,$order" >/dev/null
    else
      efibootmgr -o "$num" >/dev/null
    fi
    echo "limine-set-primary: Limine ($num) set first in BootOrder"
  '';
}
