# Boots a VM with Secure Boot enforced through the real installer, helper and
# snapshot sync. Not part of `nix flake check`; run it with:
#   nix build --impure -L -f tests/secure-boot-vm.nix
let
  flake = builtins.getFlake (toString ../.);
  pkgs = flake.nixosConfigurations.nixos.pkgs;
  limine = pkgs.limine;
  secureBoot = pkgs.callPackage ../pkgs/secure-boot.nix { };
  # The same helper once the EAC entry is enabled on a machine set up before.
  withEacKey = pkgs.writeShellScriptBin "secure-boot-eac" ''
    exec ${pkgs.callPackage ../pkgs/secure-boot.nix {
      extraCa = (pkgs.callPackage ../pkgs/eac { }).signingKey;
      extraCaName = "CachyOS EAC CA";
    }}/bin/secure-boot "$@"
  '';
  # The VM root is not Btrfs, so stand in for snapshot discovery and clones and
  # let the "snapshot" boot the normal root with a recognisable command line.
  sync = pkgs.writers.writePython3Bin "sync-test" { doCheck = false; } ''
    import importlib.util, sys
    spec = importlib.util.spec_from_file_location("sync", "${../pkgs/limine-snapper-sync.py}")
    sync = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sync)
    label, *argv = sys.argv[1:]
    sync.load_snapshots = lambda args, gens: [
        {"num": 1, "date": "2026-01-01 00:00:00", "description": label, "gen": gens[max(gens)]}
    ]
    sync.manage_clones = lambda args, snapshots: {1: "clone"}
    sync.cmdline_for = lambda gen, args, clone: " ".join(
        [f"init={gen['init']}", *gen["params"], f"snapshot_test={label}"]
    )
    sys.exit(sync.main([
        "--secure-boot", "--pristine-efi", "${limine}/share/limine/BOOTX64.EFI",
        "--root-spec", "x", "--root-device", "x", *argv,
    ]))
  '';
in
pkgs.testers.runNixOSTest {
  name = "secure-boot-snapshots";
  nodes.machine = {
    virtualisation = {
      useBootLoader = true;
      useEFIBoot = true;
      efi.keepVariables = true;
    };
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
        additionalFiles."efi/limine-recovery/BOOTX64.EFI" = "${limine}/share/limine/BOOTX64.EFI";
      };
    };
    environment.systemPackages = [
      secureBoot
      sync
      withEacKey
      limine
      pkgs.efibootmgr
      pkgs.sbctl
      pkgs.sbsigntool
    ];
  };
  testScript = ''
    BASE = "/boot/limine/limine.conf"
    MENU = "/boot/efi/limine/limine.conf"

    def sync(label, *flags):
        machine.succeed(f"sync-test {label} {' '.join(flags)}")

    def boot_snapshot_by_default():
        entry = "Snapshots/Snapshot 1 - 2026-01-01 00:00 (first)"
        machine.succeed(f"sed -i '/^default_entry/d; 1i default_entry: {entry}' {BASE}")

    def reboot():
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("multi-user.target")

    machine.start()
    machine.wait_for_unit("multi-user.target")

    with subtest("installer signs Limine, firmware not enforcing"):
        print(machine.succeed("secure-boot status"))

    with subtest("activation before the first install changes nothing"):
        sync("early")
        machine.fail(f"test -e {MENU}")
        machine.succeed("mv /var/lib/sbctl /root/sbctl")
        sync("early")
        machine.succeed("mv /root/sbctl /var/lib/sbctl")
        machine.succeed("secure-boot status")

    with subtest("re-signed snapshot menu boots with Secure Boot off"):
        boot_snapshot_by_default()
        sync("first", "--installed")
        machine.succeed(f"grep -q 'kernel_path: .*#' {MENU}")
        print(machine.succeed("secure-boot status"))
        reboot()
        machine.succeed("grep -q snapshot_test=first /proc/cmdline")

    with subtest("helper enrolls keys and Secure Boot enforces them"):
        machine.succeed("secure-boot enroll")
        machine.succeed("efibootmgr | grep 'NixOS recovery'")
        machine.succeed("cmp /boot/efi/limine-recovery/BOOTX64.EFI ${limine}/share/limine/BOOTX64.EFI")
        reboot()
        print(machine.succeed("secure-boot status"))
        machine.succeed("secure-boot status | grep 'Secure Boot: on'")
        machine.succeed("grep -q snapshot_test=first /proc/cmdline")

    with subtest("an older generation editing its own menu is harmless"):
        machine.succeed(f"echo '# changed' >> {BASE}")
        machine.succeed("secure-boot status")
        reboot()
        machine.succeed("grep -q snapshot_test=first /proc/cmdline")
        sync("first")
        machine.fail(f"grep -q '# changed' {MENU}")

    with subtest("a failed signature leaves a bootable pair"):
        machine.succeed("mv /var/lib/sbctl/keys/db/db.key /root/")
        machine.fail("sync-test second")
        machine.succeed("secure-boot status")
        machine.succeed("mv /root/db.key /var/lib/sbctl/keys/db/")

    with subtest("reinstalling and syncing again still boots"):
        machine.succeed("/run/current-system/bin/switch-to-configuration boot")
        sync("second", "--installed")
        machine.succeed("secure-boot status")
        reboot()
        machine.succeed("secure-boot status | grep 'Secure Boot: on'")

    with subtest("the EAC key is added while Secure Boot is on"):
        assert "EAC key:     not added" in machine.succeed("secure-boot-eac status")
        print(machine.succeed("secure-boot-eac enroll 2>&1"))
        reboot()
        status = machine.succeed("secure-boot-eac status")
        print(status)
        assert "Secure Boot: on" in status and "EAC key:     added" in status
        machine.fail("ls /var/lib/sbctl/keys/custom/db/*.der")

    with subtest("a tampered menu is refused"):
        machine.succeed(f"echo '# evil' >> {MENU}")
        machine.fail("secure-boot status")
  '';
}
