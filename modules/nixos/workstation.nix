{ config, lib, pkgs, user, ... }:
let
  jbConsoleFont = pkgs.callPackage ../../pkgs/jetbrains-mono-console-font.nix { };

  # Matches the active Tokyo Night palette; theme.py rewrites the live copy in
  # /var/lib/greetd-theme/style.css whenever the user changes themes.
  greeterCss = builtins.replaceStrings
    [
      "__BG__"
      "__FG__"
      "__BRIGHT__"
      "__MUTED__"
      "__SURFACE__"
      "__BORDER__"
      "__ACCENT__"
      "__ACCENT_FG__"
      "__RED__"
      "__GREEN__"
      "__YELLOW__"
    ]
    [
      "#1a1b26"
      "#a9b1d6"
      "#acb0d0"
      "#787c99"
      "#32344a"
      "#444b6a"
      "#7aa2f7"
      "#000000"
      "#f7768e"
      "#9ece6a"
      "#e0af68"
    ]
    (builtins.readFile ../../home/gui/theme/greeter.css.in);

  regreetSettings = {
    skip_selection = false;
    background = {
      path = "/var/lib/greetd-theme/background.jpg";
      fit = "Cover";
    };
    GTK.application_prefer_dark_theme = true;
    appearance.greeting_msg = "Welcome back";
    widget.clock = {
      format = "%A, %B %-d%n%I:%M %p";
      resolution = "500ms";
      valign = "top";
      halign = "center";
      label_width = 380;
      locale = "en_US";
    };
    commands = {
      reboot = [ "/run/current-system/sw/bin/systemctl" "reboot" ];
      poweroff = [ "/run/current-system/sw/bin/systemctl" "poweroff" ];
    };
  };

  regreetLauncher = pkgs.writeShellScript "regreet-launch" ''
    cfg=/etc/greetd/regreet.toml
    if [ ! -e /var/lib/greetd-theme/background.jpg ] && [ -e /var/lib/greetd-theme/background.png ]; then
      cfg=/etc/greetd/regreet-png.toml
    fi
    style=/etc/greetd/regreet.css
    if [ -r /var/lib/greetd-theme/style.css ]; then
      style=/var/lib/greetd-theme/style.css
    fi
    exec ${pkgs.regreet}/bin/regreet --config "$cfg" --style "$style"
  '';
in
{
  boot.loader.limine = {
    enable = true;
    maxGenerations = 10;
    # Don't allow editing kernel cmdline from the menu (init=/bin/sh).
    enableEditor = false;
    # Tokyo Night look: scenic wallpaper, translucent terminal background,
    # Tokyo Night palette, NixOS branding.
    style = {
      wallpapers = [ ../../wallpapers/tokyo-night/0-beach-tokyo-night.jpg ];
      backdrop = "1a1b26";
      interface = {
        branding = "NixOS";
        brandingColor = "9ece6a";
        helpColor = "9ece6a";
        helpColorBright = "9ece6a";
      };
      graphicalTerminal = {
        enable = true;
        foreground = "c0caf5";
        brightForeground = "c0caf5";
        background = "801a1b26";
        brightBackground = "24283b";
        palette = "15161e;f7768e;9ece6a;e0af68;7aa2f7;bb9af7;7dcfff;a9b1d6";
        brightPalette = "414868;f7768e;9ece6a;e0af68;7aa2f7;bb9af7;7dcfff;c0caf5";
        margin = 64;
        marginGradient = 4;
      };
    };
  };
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Animated boot splash: adi1090x "hexagon" theme (preview 34).
  boot.plymouth = {
    enable = true;
    theme = "hexagon";
    themePackages = [ pkgs.adi1090x-plymouth-themes ];
  };

  # Load the Intel KMS drivers in initrd so Plymouth runs on the DRM renderer
  # (i915 for current gen, xe for newer Intel / Framework 13 Pro).
  boot.initrd.kernelModules = [ "i915" "xe" ];

  networking.networkmanager.enable = true;

  # LocalSend: LAN discovery (UDP multicast) and HTTP file transfer port.
  networking.firewall.allowedTCPPorts = [ 53317 ];
  networking.firewall.allowedUDPPorts = [ 53317 ];

  # Desktop: Hyprland (Wayland tiling compositor) with a themed ReGreet login.
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
    withUWSM = false;
  };
  services.displayManager.regreet = {
    enable = true;
    cageArgs = [ "-s" "-d" "-m" "last" ];
    settings = regreetSettings;
    theme = {
      package = pkgs.adw-gtk3;
      name = "adw-gtk3-dark";
    };
    iconTheme = {
      package = pkgs.papirus-icon-theme;
      name = "Papirus-Dark";
    };
    cursorTheme = {
      package = pkgs.bibata-cursors;
      name = "Bibata-Modern-Ice";
    };
    font = {
      package = pkgs.nerd-fonts.jetbrains-mono;
      name = "JetBrainsMono Nerd Font";
      size = 13;
    };
    extraCss = greeterCss;
  };
  services.greetd.settings.default_session.command = lib.mkForce (
    "${pkgs.coreutils}/bin/env XDG_DATA_DIRS=${config.services.displayManager.sessionData.desktops}/share:/run/current-system/sw/share "
    + "${pkgs.dbus}/bin/dbus-run-session ${pkgs.cage}/bin/cage -s -d -m last -- ${regreetLauncher}"
  );
  environment.etc."greetd/regreet-png.toml".source =
    (pkgs.formats.toml { }).generate "regreet-png.toml" (
      regreetSettings
      // {
        background = regreetSettings.background // {
          path = "/var/lib/greetd-theme/background.png";
        };
      }
    );

  # ReGreet reads the same palette and wallpaper as the desktop; theme.py
  # updates these files on each theme switch, and the defaults seed first boot.
  system.activationScripts.greetdTheme = ''
    install -d -o root -g users -m 0775 /var/lib/greetd-theme
    if [ ! -e /var/lib/greetd-theme/background.jpg ]; then
      install -o root -g users -m 0664 ${../../wallpapers/tokyo-night/0-beach-tokyo-night.jpg} /var/lib/greetd-theme/background.jpg || true
    fi
    if [ ! -e /var/lib/greetd-theme/style.css ]; then
      install -o root -g users -m 0664 ${pkgs.writeText "regreet-default.css" greeterCss} /var/lib/greetd-theme/style.css || true
    fi
  '';

  # ReGreet's Reboot / Power Off buttons run as the unprivileged greeter user.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (subject.user == "greeter" &&
          (action.id == "org.freedesktop.login1.reboot" ||
           action.id == "org.freedesktop.login1.reboot-multiple-sessions" ||
           action.id == "org.freedesktop.login1.power-off" ||
           action.id == "org.freedesktop.login1.power-off-multiple-sessions")) {
        return polkit.Result.YES;
      }
    });
  '';

  # Portals for Hyprland: screenshots/screen sharing + GTK file pickers.
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config.common.default = [
      "hyprland"
      "gtk"
    ];
  };

  # Electron/Chromium apps run as native Wayland clients.
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # Secret Service unlocked by the login password.
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = true;
  programs.seahorse.enable = true;

  # PAM configs for the Quickshell lock screen (pam_start_confdir reads its
  # own directory, so fingerprint and password are separate conversations).
  environment.etc."quickshell/lock-pam/fingerprint.conf".text = ''
    auth required ${config.services.fprintd.package}/lib/security/pam_fprintd.so max-tries=1 timeout=20
  '';
  environment.etc."quickshell/lock-pam/password.conf".text = ''
    auth required ${pkgs.linux-pam}/lib/security/pam_unix.so
  '';
  services.udisks2.enable = true;

  # Default terminal for apps / xdg-terminal-exec.
  xdg.terminal-exec = {
    enable = true;
    settings.default = [ "com.mitchellh.ghostty.desktop" ];
  };

  # 1Password app + CLI, with polkit unlock and Zen Browser extension support.
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ user.name ];
    customAllowedBrowsers = [ "zen" "zen-beta" ];
  };

  # Steam (enables 32-bit graphics, Steam hardware udev rules, controller support).
  # Hosts with a dGPU can override programs.steam.package in their host module.
  programs.steam.enable = true;

  # Audio.
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  # Virtual console (TTY) font: JetBrainsMono Nerd Font Mono.
  console = {
    font = "${jbConsoleFont}/share/consolefonts/JetBrainsMonoNerdFontMono.psf";
    packages = [ jbConsoleFont ];
  };

  # Power / thermal management (both hosts are Intel laptops).
  services.power-profiles-daemon.enable = true;
  services.upower.enable = true;
  services.thermald.enable = true;
  services.fwupd.enable = true;

  # Keep the battery capped at 80% but start charging below 70%, avoiding the
  # "stuck at 50%" pending-charge state of a 50/80 threshold pair.
  # Write start before end, verify the EC accepted both values, and retry:
  # the Dell firmware can transiently reject a write during boot.
  systemd.services.battery-charge-thresholds = {
    description = "Set battery charge thresholds (70-80%)";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-udevd.service" "power-profiles-daemon.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.writeShellScript "battery-charge-thresholds" ''
        for b in /sys/class/power_supply/BAT*; do
          [ -w "$b/charge_control_end_threshold" ] || continue
          for _ in 1 2 3 4 5; do
            echo 70 > "$b/charge_control_start_threshold" 2>/dev/null || true
            echo 80 > "$b/charge_control_end_threshold" 2>/dev/null || true
            start=$(cat "$b/charge_control_start_threshold" 2>/dev/null || true)
            end=$(cat "$b/charge_control_end_threshold" 2>/dev/null || true)
            if [ "$start" = "70" ] && [ "$end" = "80" ]; then
              break
            fi
            sleep 1
          done
        done
      ''}";
    };
  };

  # Input.
  services.libinput.enable = true;

  # Fingerprint auth (Goodix 27c6:63ac is supported by libfprint's goodixmoc).
  # Use it for sudo and polkit prompts.
  services.fprintd = {
    enable = true;
    enablePam = false;
  };
  security.pam.services.sudo.fprintAuth = true;
  security.pam.services.polkit-1.fprintAuth = true;

  # Printing.
  services.printing.enable = true;

  # Bluetooth. Experimental enables BlueZ's advertisement monitor, which Pods
  # uses for case battery, lid state and auto-connect while AirPods are nearby.
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  hardware.bluetooth.settings.General.Experimental = true;

  # Performance / storage baselines (filesystem-specific bits live in hosts).
  services.fstrim.enable = true;
  zramSwap.enable = true;

  security.polkit.enable = true;

  programs.dconf.enable = true;
  services.gvfs.enable = true;

  environment.systemPackages = with pkgs; [
    neovim
    ghostty
    btop
    fastfetch
    dconf-editor
    opencode
    firefox
    btrfs-progs
    efibootmgr
    nushell
  ];

  environment.variables.EDITOR = "nvim";

  # Keep the store tidy on this workstation.
  programs.nh = {
    enable = true;
    clean = {
      enable = true;
      extraArgs = "--keep-since 14d --keep 5";
    };
  };
  nix.gc.automatic = lib.mkForce false;
}
