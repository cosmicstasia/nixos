# Check and turn on UEFI Secure Boot for the Limine setup in workstation.nix.
# extraCa is a directory with one more certificate to trust (see eac.nix).
{ writeShellApplication, coreutils, e2fsprogs, efibootmgr, gnugrep, gnused, sbctl, sbsigntool, util-linux
, espMountPoint ? "/boot", extraCa ? null, extraCaName ? "" }:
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
    db="$vars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f"
    extra_ca=${if extraCa == null then "" else "${extraCa}"}
    extra_ca_name="${extraCaName}"
    vendor="$(tr '[:upper:]' '[:lower:]' 2>/dev/null </sys/class/dmi/id/sys_vendor || true)"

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

    # Some firmware hides its variables after a full key erase; reading them as
    # "off" would send the user round in circles.
    variables_hidden() {
      [ ! -e "$vars/SetupMode-$global" ] || [ ! -e "$vars/SecureBoot-$global" ]
    }

    extra_ca_missing() {
      [ -n "$extra_ca" ] && ! grep -qaF "$extra_ca_name" "$db" 2>/dev/null
    }

    setup_mode_help() {
      echo "  1. systemctl reboot --firmware-setup"
      case "$vendor" in
        *framework*)
          cat <<'HELP'
      2. Open Administer Secure Boot (F2 while starting). Turn Enforce Secure
         Boot off and choose Restore Secure Boot to Factory Settings. Save,
         restart and open the same menu again.
      3. Under PK Options, delete the Platform Key (PK) and nothing else. Do NOT use
         "Erase all Secure Boot Settings": on several Framework models that
         hides the settings from Linux and the keys cannot be added.
      4. Boot back into NixOS and run: sudo secure-boot enroll
    HELP
          ;;
        *)
          cat <<'HELP'
      2. In the Secure Boot settings, delete the Platform Key (PK), or all keys if
         there is no separate option. This enters setup mode.
      3. Boot back into NixOS and run: sudo secure-boot enroll
    HELP
          ;;
      esac
    }

    status() {
      if variables_hidden; then
        echo "Secure Boot: unknown, the firmware is hiding its settings"
        echo "Restore the factory Secure Boot settings in the firmware, then:"
        setup_mode_help
        return 1
      fi
      if [ "$(flag SecureBoot)" = 1 ]; then
        echo "Secure Boot: on"
      elif [ "$(flag SetupMode)" = 1 ]; then
        echo "Secure Boot: off, firmware ready for keys (setup mode)"
      else
        echo "Secure Boot: off"
      fi
      if [ -n "$extra_ca" ]; then
        if extra_ca_missing; then
          echo "EAC key:     not added (run: sudo secure-boot enroll)"
        else
          echo "EAC key:     added"
        fi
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

    unlock_keys() {
      local name file
      # The kernel marks the key variables immutable.
      for name in PK KEK db; do
        for file in "$vars/$name"-*; do
          if [ -e "$file" ]; then chattr -i "$file"; fi
        done
      done
    }

    # sbctl's --custom adds whatever is in this directory. Only keep the
    # certificate there while enrolling.
    custom=/var/lib/sbctl/keys/custom/db
    stage_extra_ca() {
      [ -n "$extra_ca" ] || return 0
      trap 'rm -f "$custom"/nixos-extra-ca.der' EXIT
      install -Dm644 "$extra_ca"/*.der "$custom/nixos-extra-ca.der"
    }

    enroll() {
      if variables_hidden; then
        status
        exit 1
      fi
      if ! check_loader; then
        echo "Not enrolling: fix the problem above first." >&2
        exit 1
      fi
      if [ "$(flag SetupMode)" != 1 ]; then
        if [[ "$(sbctl list-enrolled-keys 2>/dev/null)" != *"Database Key"* ]]; then
          echo
          echo "The firmware does not hold this machine's keys and will not accept new ones yet."
          setup_mode_help
          exit 1
        fi
        if ! extra_ca_missing; then
          echo "All keys are already enrolled."
          return
        fi
        # Signed with this machine's own key, so no setup mode is needed.
        stage_extra_ca
        unlock_keys
        sbctl enroll-keys --append --partial db --custom
        if extra_ca_missing; then
          echo "The firmware did not keep the $extra_ca_name certificate. Add all keys together instead:" >&2
          setup_mode_help >&2
          exit 1
        fi
        echo "Added the $extra_ca_name certificate."
        return
      fi

      # Microsoft's and the vendor's keys stay trusted: GPU, dock and firmware
      # update code is signed with them, and a machine can fail to start without.
      local keys=(--microsoft)
      # Built-in keys end up twice on some ASUS and Gigabyte boards, which then
      # refuse to start.
      if [ -e "$vars/dbDefault-$global" ] && [ -e "$vars/KEKDefault-$global" ] \
        && [[ ! $vendor =~ asus|gigabyte ]]; then
        keys+=(--firmware-builtin)
      fi
      if [ -n "$extra_ca" ]; then keys+=(--custom); fi
      stage_extra_ca
      unlock_keys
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
