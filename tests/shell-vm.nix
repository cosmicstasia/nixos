# Runs the real desktop shell in a Hyprland session and uses it with a
# keyboard. Not part of `nix flake check`; run it with:
#   nix build --impure -L -f tests/shell-vm.nix
let
  flake = builtins.getFlake (toString ../.);
  system = flake.nixosConfigurations.framework;
  inherit (system) pkgs;
  home = system.config.home-manager.users.anastasia;
in
pkgs.testers.runNixOSTest {
  name = "desktop-shell";
  enableOCR = true;
  nodes.machine = {
    virtualisation = {
      memorySize = 4096;
      cores = 4;
      qemu.options = [ "-vga none -device virtio-gpu-pci" ];
    };
    users.users.anastasia = {
      isNormalUser = true;
      uid = 1000;
      password = "hunter2";
      extraGroups = [ "wheel" ];
    };
    programs.hyprland = {
      enable = true;
      package = system.config.programs.hyprland.package;
    };
    networking.networkmanager.enable = true;
    security.polkit = { enable = true; enablePkexecWrapper = true; };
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
      systemPackages = [ home.home.path ];
      etc."network-test/shell.qml".text = ''
        import Quickshell
        import Quickshell.Networking
        import QtQuick
        ShellRoot { Timer { interval: 500; repeat: true; running: true
          onTriggered: console.warn("DEVICES", Networking.devices.values.length) } }
      '';
      etc."hyprland-test.lua".text = ''
        hl.config({ misc = { disable_hyprland_logo = true } })
      '';
    };
    systemd.user.services.shell = {
      environment.QT_QPA_PLATFORM = "wayland";
      path = [ "/run/current-system/sw" "/run/wrappers" ];
      serviceConfig.ExecStart = "${pkgs.quickshell}/bin/quickshell -p ${../home/gui/quickshell/main}";
    };
    fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];
  };
  testScript = ''
    RUN = "/run/user/1000"

    def user(command):
        return f"su - anastasia -c 'export XDG_RUNTIME_DIR={RUN} DBUS_SESSION_BUS_ADDRESS=unix:path={RUN}/bus WAYLAND_DISPLAY=wayland-1; {command}'"

    def ipc(call):
        return machine.succeed(user(f"quickshell -p ${../home/gui/quickshell/main} ipc call {call}"))

    def layers(name):
        out = machine.execute(user(
            f"HYPRLAND_INSTANCE_SIGNATURE=$(ls {RUN}/hypr | head -1) hyprctl layers | grep -c \"namespace: {name}\""
        ))[1]
        return int(out.strip() or 0)

    def ask(name):
        machine.succeed(user(
            f"systemd-run --user --unit=ask-{name} -p StandardOutput=file:/tmp/{name} -p RemainAfterExit=yes /run/wrappers/bin/pkexec /run/current-system/sw/bin/id -un"
        ))

    machine.wait_for_unit("multi-user.target")
    machine.wait_for_file(f"{RUN}/hypr")
    machine.wait_until_succeeds(user("systemctl --user show-environment | grep WAYLAND_DISPLAY"))
    machine.succeed("install -d -o anastasia /home/anastasia/.local /home/anastasia/.local/state /home/anastasia/.local/state/dotfiles")
    machine.succeed("touch /home/anastasia/.local/state/dotfiles/welcome-seen")
    machine.succeed(user("systemctl --user start shell"))
    machine.wait_until_succeeds(user("quickshell -p ${../home/gui/quickshell/main} ipc call plugins ping"), timeout=60)
    machine.sleep(5)
    machine.screenshot("desktop")

    with subtest("a wrong password is explained, then the right one works"):
        ask("first")
        machine.sleep(4)
        machine.send_chars("nope\n")
        machine.sleep(5)
        machine.screenshot("polkit-wrong")
        assert any("again" in text for text in machine.get_screen_text_variants())
        machine.send_chars("hunter2\n")
        machine.wait_until_succeeds("grep root /tmp/first", timeout=30)

    with subtest("two admin prompts at once are both answered"):
        ask("second")
        ask("third")
        machine.sleep(4)
        machine.send_chars("hunter2\n")
        machine.sleep(4)
        assert layers("polkit") == 1, "the second prompt is not shown"
        machine.send_chars("hunter2\n")
        machine.wait_until_succeeds("grep root /tmp/second && grep root /tmp/third", timeout=30)
        machine.sleep(1)
        assert layers("polkit") == 0

    with subtest("Escape cancels a prompt"):
        ask("fourth")
        machine.sleep(3)
        machine.send_key("esc")
        machine.sleep(2)
        assert layers("polkit") == 0
        machine.fail("grep root /tmp/fourth")

    with subtest("the power menu ignores keys once it is closing"):
        ipc("power toggle")
        machine.sleep(2)
        machine.send_key("esc")
        machine.send_key("p")
        machine.sleep(3)
        machine.succeed("true")

    with subtest("the launcher copies a result and asks before shutting down"):
        ipc("launcher toggle")
        machine.sleep(2)
        machine.send_chars("1,200 * 3")
        machine.sleep(2)
        machine.screenshot("launcher-calc")
        machine.send_key("ret")
        machine.sleep(1)
        assert "3600" in machine.succeed(user("WAYLAND_DISPLAY=wayland-1 wl-paste")).replace(",", "")
        ipc("launcher toggle")
        machine.sleep(2)
        machine.send_chars("shut down")
        machine.sleep(2)
        machine.send_key("ret")
        machine.sleep(1)
        machine.screenshot("launcher-confirm")
        machine.send_key("esc")
        machine.send_key("esc")
        machine.sleep(2)
        machine.succeed("true")
        assert layers("launcher") == 0

    with subtest("Escape closes every popup"):
        for call in ["calendar toggle", "quicksettings toggle", "notifications center", "cheatsheet toggle",
                     "plugins open weather", "plugins open monitor", "plugins open clipboard",
                     "plugins open world-clock", "plugins open reminders", "plugins open agents"]:
            before = layers("")
            ipc(call)
            machine.sleep(2)
            opened = layers("")
            machine.send_key("esc")
            machine.sleep(1)
            print(f"{call}: {before} -> {opened} -> {layers(str())}")
            assert opened > before, f"{call} did not open"
            assert layers("") == before, f"{call} did not close"

    with subtest("a shell started before NetworkManager still finds it"):
        machine.succeed("systemctl stop NetworkManager")
        machine.succeed(user("systemd-run --user --unit=network-test -p StandardError=file:/tmp/network -p StandardOutput=file:/tmp/network quickshell -p /etc/network-test"))
        machine.wait_until_succeeds("grep 'DEVICES 0' /tmp/network", timeout=30)
        machine.succeed("systemctl start NetworkManager")
        machine.wait_until_succeeds("grep 'DEVICES [1-9]' /tmp/network", timeout=30)
        machine.succeed("systemctl restart NetworkManager")
        machine.sleep(3)
        machine.succeed("tail -1 /tmp/network | grep 'DEVICES [1-9]'")

    with subtest("no faults in the shell's log"):
        shell_log = machine.succeed("journalctl _UID=1000 -o cat | grep -E \"WARN scene|WARN qml|ERROR|TypeError|ReferenceError\" | grep -v portal || true")
        print(shell_log)
        for fault in ["TypeError", "ReferenceError", "Binding loop", "failed to load", "Unable to assign"]:
            assert fault not in shell_log, fault
  '';
}
