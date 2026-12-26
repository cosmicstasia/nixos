# Locks a real Hyprland session in a VM with the same units, script and QML the
# laptops use. Not part of `nix flake check`; run it with:
#   nix build --impure -L -f tests/lock-screen-vm.nix
let
  flake = builtins.getFlake (toString ../.);
  system = flake.nixosConfigurations.framework;
  inherit (system) pkgs;
  home = system.config.home-manager.users.anastasia;
  units = "${home.home-files}/.config/systemd/user";
  lockScreen = pkgs.callPackage ../pkgs/lock-screen.nix { };
in
pkgs.testers.runNixOSTest {
  name = "lock-screen";
  enableOCR = true;
  nodes.machine = {
    virtualisation = {
      memorySize = 3072;
      cores = 4;
      qemu.options = [ "-vga none -device virtio-gpu-pci" ];
    };
    users.users.anastasia = {
      isNormalUser = true;
      uid = 1000;
      password = "hunter2";
    };
    programs.hyprland = {
      enable = true;
      package = system.config.programs.hyprland.package;
    };
    services.greetd = {
      enable = true;
      settings = {
        default_session.command = "${pkgs.greetd}/bin/agreety --cmd sh";
        initial_session = {
          user = "anastasia";
          command = "Hyprland --config /etc/hyprland-test.lua";
        };
      };
    };
    environment = {
      systemPackages = [ lockScreen pkgs.jq pkgs.foot ];
      etc = {
        "hyprland-test.lua".text = ''
          hl.config({ misc = { disable_hyprland_logo = true, allow_session_lock_restore = true } })
        '';
        inherit (system.config.environment.etc)
          "quickshell/lock-pam/fingerprint.conf"
          "quickshell/lock-pam/password.conf"
          ;
      };
    };
    systemd.user.targets.hyprland-session.description = "Test session";
    systemd.packages = [
      (pkgs.runCommand "lock-units" { } ''
        install -Dm644 -t $out/lib/systemd/user ${units}/lock-screen.service ${units}/lock-screen-fallback.service
      '')
    ];
    security.pam.services.swaylock.fprintAuth = false;
    fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];
  };
  testScript = ''
    import json

    RUN = "/run/user/1000"
    CONFIG = "/home/anastasia/.config/quickshell/lock"

    def user(command):
        return f"su - anastasia -c 'export XDG_RUNTIME_DIR={RUN}; {command}'"

    def locked():
        out = machine.succeed(user(
            f"HYPRLAND_INSTANCE_SIGNATURE=$(ls {RUN}/hypr | head -1) hyprctl -j locked"
        ))
        return json.loads(out)["locked"]

    def active(unit):
        return machine.execute(user(f"systemctl --user is-active {unit}"))[0] == 0

    def unlock():
        machine.send_chars("hunter2\n")
        machine.wait_until_fails(f"test -e {RUN}/quickshell-lock.ready")
        machine.wait_until_succeeds(user("! systemctl --user is-active lock-screen lock-screen-fallback"))
        assert not locked()

    machine.wait_for_unit("multi-user.target")
    machine.wait_for_file(f"{RUN}/hypr")
    machine.wait_until_succeeds(user("systemctl --user show-environment | grep WAYLAND_DISPLAY"))
    machine.succeed("install -d -o anastasia /home/anastasia/.config /home/anastasia/.config/quickshell")
    machine.succeed(f"cp -r ${../home/gui/quickshell/lock} {CONFIG}")
    machine.succeed(user("systemctl --user start hyprland-session.target"))
    assert not locked()

    with subtest("locks and unlocks with a password"):
        machine.succeed(user("time lock-screen"))
        assert locked()
        machine.sleep(2)
        machine.screenshot("locked")
        machine.send_chars("wrong\n")
        machine.sleep(4)
        assert locked()
        machine.screenshot("wrong-password")
        unlock()

    with subtest("a command that mentions the lock screen does not stop it"):
        machine.succeed("systemd-run ${pkgs.python3}/bin/python3 -c 'import time; time.sleep(600)' /bin/qs --config lock")
        machine.succeed(user("lock-screen --wait"))
        assert locked() and active("lock-screen")

    with subtest("a second request and a wake-up are harmless"):
        pid = machine.succeed(user("systemctl --user show -P MainPID lock-screen"))
        machine.succeed(user("lock-screen; lock-screen --resume"))
        assert pid == machine.succeed(user("systemctl --user show -P MainPID lock-screen"))

    with subtest("comes back after a crash and still unlocks"):
        machine.succeed(user("systemctl --user kill -s KILL lock-screen"))
        machine.sleep(2)
        machine.wait_until_succeeds(f"test -e {RUN}/quickshell-lock.ready")
        assert locked() and active("lock-screen") and not active("lock-screen-fallback")
        unlock()

    with subtest("a typed password is forgotten"):
        machine.succeed(user("lock-screen"))
        machine.sleep(2)
        machine.send_chars("hunter2")
        machine.sleep(33)
        machine.send_chars("\n")
        machine.sleep(3)
        assert locked()

    with subtest("shows Caps Lock and goes quiet"):
        machine.send_key("caps_lock")
        machine.sleep(2)
        machine.screenshot("caps-lock")
        machine.send_key("caps_lock")
        machine.sleep(28)
        ticks = "awk '{print $14+$15}' /proc/$(su - anastasia -c 'XDG_RUNTIME_DIR=/run/user/1000 systemctl --user show -P MainPID lock-screen')/stat"
        before = int(machine.succeed(ticks))
        machine.sleep(10)
        used = int(machine.succeed(ticks)) - before
        print(f"CPU while resting: {used} ticks in 10 s")
        # The VM draws in software, where the blinking cursor alone costs over
        # 100. Running animations cost around 1600.
        assert used < 400
        unlock()

    with subtest("a lock requested during the fade-out is not lost"):
        machine.succeed(user("lock-screen"))
        machine.sleep(2)
        machine.send_chars("hunter2\n")
        machine.wait_until_fails(f"test -e {RUN}/quickshell-lock.ready")
        machine.succeed(user("lock-screen"))
        assert locked() and active("lock-screen")
        machine.sleep(2)
        unlock()

    with subtest("the backup locks when the lock screen is broken"):
        machine.succeed(f"echo 'broken {{' >> {CONFIG}/LockSurface.qml")
        print(machine.succeed(user("time lock-screen --wait 2>&1")))
        assert locked() and active("lock-screen-fallback") and not active("lock-screen")
        machine.sleep(1)
        machine.screenshot("fallback")
        machine.succeed(user("lock-screen"))
        unlock()

    with subtest("says so when nothing can lock"):
        machine.succeed("mkdir -p /run/systemd/user/lock-screen-fallback.service.d")
        machine.succeed("printf '[Service]\\nExecStart=\\nExecStart=/bin/false\\nRestart=no\\n' > /run/systemd/user/lock-screen-fallback.service.d/x.conf")
        machine.succeed(user("systemctl --user daemon-reload"))
        machine.fail(user("lock-screen"))
        assert not locked()
  '';
}
