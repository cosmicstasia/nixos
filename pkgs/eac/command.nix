# `eac`: restart into the EAC boot entry and check that it qualifies.
{ writeShellApplication, coreutils, efibootmgr, gnugrep, gnused, python3, systemd, util-linux
, label, esp, caName }:
writeShellApplication {
  name = "eac";
  runtimeInputs = [ coreutils efibootmgr gnugrep gnused python3 systemd util-linux ];
  text = ''
    vars=/sys/firmware/efi/efivars
    global=8be4df61-93ca-11d2-aa0d-00e098032b8c

    usage() {
      cat <<'USAGE'
    Usage: sudo eac reboot    restart once into the entry for anti-cheat games
           sudo eac status    check everything the anti-cheat looks at
    USAGE
    }

    flag() {
      od -An -tu1 -j4 -N1 "$vars/$1-$global" 2>/dev/null | tr -d ' '
    }

    boot_number() {
      efibootmgr | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\)\*\{0,1\} ${label}\t.*/\1/p' | head -n1
    }

    # Behind the normal entry: Limine only finds entries in BootOrder.
    install_entry() {
      local source disk part number order
      [ -d "$vars" ] || return 0 # installing from another system
      if [ -z "$(boot_number)" ]; then
        source="$(findmnt -no SOURCE ${esp})"
        disk="/dev/$(lsblk -no PKNAME "$source")"
        part="$(cat "/sys/class/block/''${source##*/}/partition")"
        efibootmgr -q -C -d "$disk" -p "$part" -L '${label}' -l '\efi\nixos-eac\systemd-bootx64.efi'
      fi
      number="$(boot_number)"
      order="$(efibootmgr | sed -n 's/^BootOrder: //p')"
      if [[ ",$order," != *",$number,"* ]]; then
        efibootmgr -q -o "''${order:+$order,}$number"
      fi
    }

    ca_enrolled() {
      grep -qaF '${caName}' "$vars"/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f 2>/dev/null
    }

    failed=0
    check() { # description, then a command that succeeds when it is fine
      local text="$1"
      shift
      if "$@" >/dev/null 2>&1; then
        echo "  ok    $text"
      else
        echo "  FAIL  $text"
        failed=1
      fi
    }
    # Devices that bypass the IOMMU have an "identity" group.
    iommu_on() {
      grep -qx -e DMA -e DMA-FQ /sys/kernel/iommu_groups/*/type &&
        ! grep -qx identity /sys/kernel/iommu_groups/*/type
    }
    # Microsoft's may appear as well: graphics firmware is signed with it.
    verified_by_vendor() {
      local names
      names="$(python3 ${./boot_authorities.py} /sys/kernel/security/tpm0/binary_bios_measurements)"
      grep -qxF '${caName}' <<<"$names" && ! grep -qvxE '${caName}|Microsoft .*' <<<"$names"
    }

    status() {
      check "Secure Boot is on" test "$(flag SecureBoot)" = 1
      check "CachyOS's key is enrolled (sudo secure-boot enroll)" ca_enrolled
      check "TPM 2.0" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
      check "boot entry exists" test -n "$(boot_number)"
      if [[ "$(uname -r)" != *-cachyos-eac ]]; then
        echo
        if [ "$failed" = 0 ]; then
          echo "Ready. Run: sudo eac reboot"
        else
          echo "Fix the lines marked FAIL first."
        fi
        return "$failed"
      fi
      check "only vendor keys were used to boot" verified_by_vendor
      check "kernel lockdown" grep -qF '[integrity]' /sys/kernel/security/lockdown
      check "only signed modules" grep -qx Y /sys/module/module/parameters/sig_enforce
      check "kexec is off" grep -qx 1 /proc/sys/kernel/kexec_load_disabled
      check "BPF security module" grep -q bpf /sys/kernel/security/lsm
      check "IOMMU protects every device" iommu_on
      check "anti-cheat service is listening" systemctl is-active easyanticheat_eos.socket
      echo
      if [ "$failed" = 0 ]; then
        echo "This boot meets the published requirements. The game has the final say."
      else
        echo "Games may refuse to start until the lines marked FAIL are fixed."
      fi
      return "$failed"
    }

    case "''${1:-}" in
      install|reboot|status)
        if [ "$(id -u)" != 0 ]; then
          usage >&2
          exit 1
        fi
        ;;
      -h|--help|help) usage; exit 0 ;;
      *) usage >&2; exit 2 ;;
    esac
    case "$1" in
      install) install_entry ;;
      status) status ;;
      reboot)
        if [ "$(flag SecureBoot)" != 1 ] || ! ca_enrolled; then
          status || true
          exit 1
        fi
        install_entry
        efibootmgr -q -n "$(boot_number)"
        systemctl reboot
        ;;
    esac
  '';
}
