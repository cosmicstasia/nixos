# Check and turn on UEFI Secure Boot for the Limine setup in workstation.nix.
{ writeShellApplication, coreutils, e2fsprogs, efibootmgr, gnugrep, gnused, sbctl, sbsigntool, util-linux
, espMountPoint ? "/boot" }:
writeShellApplication {
  name = "secure-boot";
  runtimeInputs = [ coreutils e2fsprogs efibootmgr gnugrep gnused sbctl sbsigntool util-linux ];
  text = ''
    esp=${espMountPoint}
    loader="$esp/efi/limine/BOOTX64.EFI"
    recovery='\efi\limine-recovery\BOOTX64.EFI'
    cert=/var/lib/sbctl/keys/db/db.pem
    vars=/sys/firmware/efi/efivars
    global=8be4df61-93ca-11d2-aa0d-00e098032b8c

    usage() {
      cat <<'USAGE'
    Usage: sudo secure-boot status    is the bootloader signed, and is Secure Boot on?
           sudo secure-boot enroll    add this machine's keys to the firmware
    USAGE
    }

    flag() { # last byte of an EFI variable, 0 when it is missing
      local file="$vars/$1-$global" value=0
      [ -r "$file" ] && value="$(od -An -tu1 -j4 -N1 "$file" | tr -d ' ')"
      echo "''${value:-0}"
    }

    # Everything the firmware and Limine will check at the next boot.
    check_loader() {
      local menu="$esp/efi/limine/limine.conf" hash
      [ -f "$menu" ] || menu="$esp/limine/limine.conf"
      if [ ! -f "$cert" ]; then
        echo "Keys:        missing (run update to create them)"
        return 1
      fi
      echo "Keys:        present"
      if ! sbverify --cert "$cert" "$loader" >/dev/null 2>&1; then
        echo "Bootloader:  NOT signed with this machine's key (run update)"
        return 1
      fi
      echo "Bootloader:  signed"
      hash="$(b2sum "$menu" | cut -d' ' -f1)"
      if ! grep -qaF "$hash" "$loader"; then
        echo "Boot menu:   does NOT match the bootloader; do not reboot (run update)"
        return 1
      fi
      echo "Boot menu:   matches the bootloader"
    }

    status() {
      if [ "$(flag SecureBoot)" = 1 ]; then
        echo "Secure Boot: on"
      elif [ "$(flag SetupMode)" = 1 ]; then
        echo "Secure Boot: off, firmware ready for keys (setup mode)"
      else
        echo "Secure Boot: off"
      fi
      check_loader
    }

    # An unsigned loader without a menu check, for repairs. The firmware
    # refuses it while Secure Boot is on, so it does not weaken anything.
    add_recovery_entry() {
      local source disk part order num
      efibootmgr | grep -qi 'limine-recovery' && return 0
      source="$(findmnt -no SOURCE "$esp")"
      disk="/dev/$(lsblk -no PKNAME "$source")"
      part="$(cat "/sys/class/block/''${source##*/}/partition")"
      order="$(efibootmgr | sed -n 's/^BootOrder: //p')"
      efibootmgr -C -d "$disk" -p "$part" -l "$recovery" -L "NixOS recovery (Secure Boot off)" >/dev/null
      num="$(efibootmgr | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\).*NixOS recovery.*/\1/p' | head -n1)"
      [ -n "$num" ] && [ -n "$order" ] && efibootmgr -o "$order,$num" >/dev/null
    }

    enroll() {
      local name file
      if [ "$(flag SecureBoot)" = 1 ]; then
        status
        return
      fi
      if ! check_loader; then
        echo "Not enrolling: fix the problem above first." >&2
        exit 1
      fi
      if [ "$(flag SetupMode)" != 1 ]; then
        cat >&2 <<'HELP'

    The firmware still holds its factory keys, so it will not accept new ones.
      1. systemctl reboot --firmware-setup
      2. In the Secure Boot settings, delete all keys (this enters setup mode).
      3. Boot back into NixOS and run this command again.
    HELP
        exit 1
      fi
      # Leftover key variables are marked immutable by the kernel.
      for name in PK KEK db; do
        for file in "$vars/$name"-*; do
          [ -e "$file" ] && chattr -i "$file"
        done
      done
      # Microsoft's and the vendor's keys stay trusted: GPU, dock and firmware
      # update code is signed with them, and a machine can fail to start without.
      local keys=(--microsoft)
      if [ -e "$vars/dbDefault-$global" ] && [ -e "$vars/KEKDefault-$global" ]; then
        keys+=(--firmware-builtin)
      fi
      sbctl enroll-keys "''${keys[@]}"
      add_recovery_entry || echo "warning: could not add the recovery boot entry" >&2
      echo
      echo "Keys enrolled. Reboot, turn Secure Boot on in the firmware if it is"
      echo "still off, then check with: sudo secure-boot status"
    }

    case "''${1:-status}" in
      status|enroll)
        if [ "$(id -u)" != 0 ]; then
          usage >&2
          exit 1
        fi
        "''${1:-status}"
        ;;
      -h|--help|help) usage ;;
      *) usage >&2; exit 2 ;;
    esac
  '';
}
