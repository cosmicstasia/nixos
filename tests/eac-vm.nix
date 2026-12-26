# Boots the EAC entry in a VM with Secure Boot, a TPM and an IOMMU. Not part of
# `nix flake check`; run it with:
#   nix build --impure -L -f tests/eac-vm.nix
let
  flake = builtins.getFlake (toString ../.);
  pkgs = flake.nixosConfigurations.nixos.pkgs;
in
pkgs.testers.runNixOSTest {
  name = "eac-boot-entry";
  nodes.machine =
    { config, ... }:
    {
      imports = [ ../modules/nixos/eac.nix ];
      virtualisation = {
        useBootLoader = true;
        useEFIBoot = true;
        efi.keepVariables = true;
        tpm.enable = true;
        memorySize = 3072;
        diskSize = 12288;
        qemu.options = [
          "-machine q35,kernel-irqchip=split"
          "-device intel-iommu,intremap=on"
          "-smbios type=1,manufacturer=Framework"
        ];
      };
      boot.eac.enable = true;
      boot.loader = {
        timeout = 0;
        efi.canTouchEfiVariables = true;
        limine = {
          enable = true;
          efiSupport = true;
          secureBoot = {
            enable = true;
            autoGenerateKeys = true;
            signAdditionalFiles.skip = [ "efi/limine-recovery/BOOTX64.EFI" ];
          };
          additionalFiles."efi/limine-recovery/BOOTX64.EFI" = "${pkgs.limine}/share/limine/BOOTX64.EFI";
        };
      };
      # Same driver setup as the Dell, to load its signed modules.
      services.xserver.videoDrivers = pkgs.lib.mkOverride 0 [ "nvidia" ];
      hardware.nvidia = {
        open = true;
        modesetting.enable = true;
      };
      users.users.player.isNormalUser = true;
      environment.systemPackages = [
        (pkgs.callPackage ../pkgs/secure-boot.nix {
          extraCa = config.boot.eac.packages.signingKey;
          extraCaName = "CachyOS EAC CA";
        })
        pkgs.efibootmgr
        pkgs.python3
        pkgs.zstd
        pkgs.binutils
        pkgs.sbctl
      ];
    };
  testScript = ''
    def restart():
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("multi-user.target")

    machine.start()
    machine.wait_for_unit("multi-user.target")

    with subtest("refuses to restart before the keys are there"):
        print(machine.fail("eac reboot 2>&1"))
        assert "EAC key:     not added" in machine.succeed("secure-boot status")

    with subtest("Framework instructions avoid the full erase"):
        help = machine.succeed("source <(sed -n '/^setup_mode_help() {/,/^}/p' $(command -v secure-boot)); vendor=framework; setup_mode_help")
        print(help)
        assert "delete the Platform Key (PK) and nothing else" in help

    with subtest("one enrollment covers both keys"):
        print(machine.succeed("secure-boot enroll 2>&1"))
        restart()
        status = machine.succeed("secure-boot status")
        print(status)
        assert "Secure Boot: on" in status and "EAC key:     added" in status
        assert "already enrolled" in machine.succeed("secure-boot enroll")
        print(machine.succeed("eac install; efibootmgr; eac status"))

    with subtest("restart into the signed kernel"):
        # The test driver powers the VM off instead of restarting it.
        machine.succeed("systemd-run --on-active=2 $(command -v eac) reboot")
        machine.wait_for_shutdown()
        machine.start()
        machine.wait_for_unit("multi-user.target")
        print(machine.succeed("uname -r; cat /proc/cmdline"))
        machine.succeed("uname -r | grep cachyos-eac")
        print(machine.execute("eac status; python3 ${../pkgs/eac/boot_authorities.py} /sys/kernel/security/tpm0/binary_bios_measurements")[1])
        machine.succeed("eac status")

    with subtest("signed modules load, others do not"):
        for module in ["xe", "iwlmld", "cros_ec_lpcs", "snd_sof_pci_intel_ptl", "uvcvideo", "btusb"]:
            out = machine.execute(f"modprobe {module} 2>&1")
            print(module, out)
            assert "Key was rejected" not in out[1] and "not found" not in out[1]
        # Its signature is accepted; there is just no NVIDIA card in here.
        code, out = machine.execute("modprobe nvidia 2>&1")
        print(out)
        assert "No such device" in out
        machine.succeed("cp $(modinfo -n pktgen) /tmp/unsigned.ko.zst; zstd -dq /tmp/unsigned.ko.zst; strip -g /tmp/unsigned.ko")
        assert "Key was rejected" in machine.fail("insmod /tmp/unsigned.ko 2>&1")

    with subtest("the anti-cheat service starts"):
        print(machine.execute("systemctl start easyanticheat_eos.service; systemctl status easyanticheat_eos.service --no-pager; journalctl -u easyanticheat_eos --no-pager | tail -20")[1])
        machine.succeed("systemctl is-active easyanticheat_eos.service")

    with subtest("switching is blocked here"):
        print(machine.fail("$(readlink -f /nix/var/nix/profiles/system)/bin/switch-to-configuration test 2>&1"))
        # nh runs the checks with almost nothing in PATH.
        assert "EAC boot entry" in machine.fail("system=$(readlink -f /nix/var/nix/profiles/system); PATH= $system/bin/switch-to-configuration test 2>&1")

    with subtest("the next boot is normal again"):
        restart()
        machine.fail("uname -r | grep cachyos-eac")
        machine.succeed("secure-boot status")
  '';
}
