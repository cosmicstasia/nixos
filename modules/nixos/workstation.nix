{ config, lib, pkgs, user, ... }:
let
  jbConsoleFont = pkgs.callPackage ../../pkgs/jetbrains-mono-console-font.nix { };
  batteryThresholdCtl = pkgs.callPackage ../../pkgs/battery-threshold-ctl.nix { };
  secureBoot = pkgs.callPackage ../../pkgs/secure-boot.nix {
    espMountPoint = config.boot.loader.efi.efiSysMountPoint;
    extraCa = if config.boot.eac.enable then config.boot.eac.packages.signingKey else null;
    extraCaName = "CachyOS EAC CA";
  };
  webapp = pkgs.callPackage ../../pkgs/webapp.nix { };

  # Default Tokyo Night base16 palette for the login screen; theme.py rewrites
  # /var/lib/greetd-theme/{theme.json,wallpaper,background.*} on theme changes.
  greeterDefaultTheme = pkgs.writeText "greeter-default-theme.json" (
    builtins.toJSON {
      base00 = "#1a1b26";
      base01 = "#32344a";
      base02 = "#444b6a";
      base03 = "#444b6a";
      base04 = "#787c99";
      base05 = "#a9b1d6";
      base06 = "#acb0d0";
      base07 = "#acb0d0";
      base08 = "#f7768e";
      base09 = "#e0af68";
      base0A = "#e0af68";
      base0B = "#9ece6a";
      base0C = "#449dab";
      base0D = "#7aa2f7";
      base0E = "#ad8ee6";
      base0F = "#ff7a93";
    }
  );

  greeterLauncher = pkgs.writeShellScript "quickshell-greeter" ''
    export QT_QPA_PLATFORM=wayland
    export QT_WAYLAND_DISABLE_WINDOWDECORATION=1
    export XCURSOR_THEME=Bibata-Modern-Ice
    export XCURSOR_SIZE=24
    export XDG_CACHE_HOME="''${XDG_RUNTIME_DIR:-/tmp}/greeter-cache"
    mkdir -p "$XDG_CACHE_HOME"
    # Clear tty1 and route cage/quickshell logs to the journal so nothing
    # prints on tty1 during the greeter <-> Hyprland handoff.
    printf '\033[2J\033[H' 2>/dev/null || true
    exec ${pkgs.systemd}/bin/systemd-cat -t greeter \
      ${pkgs.cage}/bin/cage -s -d -m last -- ${pkgs.quickshell}/bin/quickshell -p ${./greeter}
  '';

  hyprlandSession = pkgs.writeShellScript "hyprland-session" ''
    # Clear tty1 and keep Hyprland startup logs in the journal instead of
    # flashing on tty1.
    printf '\033[2J\033[H' 2>/dev/null || true
    exec ${pkgs.systemd}/bin/systemd-cat -t hyprland \
      ${config.programs.hyprland.package}/bin/start-hyprland
  '';
in
{
  imports = [ ./eac.nix ];

  # Separate boot entry for games that need Easy Anti-Cheat Linux v2.
  boot.eac.enable = true;

  boot.loader.limine = {
    enable = true;
    maxGenerations = 10;
    # Don't allow editing kernel cmdline from the menu (init=/bin/sh).
    enableEditor = false;
    # Sign Limine with keys generated on this machine. The firmware enforces
    # nothing until they are added with `sudo secure-boot enroll`.
    secureBoot = {
      enable = true;
      autoGenerateKeys = true;
      signAdditionalFiles.skip = [ "efi/limine-recovery/BOOTX64.EFI" ];
    };
    # Unsigned and without a menu check, so it only starts with Secure Boot off.
    additionalFiles."efi/limine-recovery/BOOTX64.EFI" =
      "${config.boot.loader.limine.package}/share/limine/BOOTX64.EFI";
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
  boot.loader.timeout = 2;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Silent graphical boot: hide kernel, udev and systemd text (and the tty1
  # cursor) so only the Plymouth animation shows from Limine to the greeter.
  boot.consoleLogLevel = 0;
  boot.kernelParams = [
    "quiet"
    "rd.systemd.show_status=auto"
    "systemd.show_status=auto"
    "rd.udev.log_level=3"
    "udev.log_level=3"
    "vt.global_cursor_default=0"
  ];

  # Animated boot splash: adi1090x "hexagon" theme (preview 34).
  boot.plymouth = {
    enable = true;
    theme = "hexagon";
    themePackages = [ pkgs.adi1090x-plymouth-themes ];
  };

  # Load the Intel KMS drivers in initrd so Plymouth runs on the DRM renderer
  # (i915 for current gen, xe for newer Intel / Framework 13 Pro).
  boot.initrd.kernelModules = [ "i915" "xe" ];

  # Keep the last Plymouth frame on screen while greetd starts cage (no flash
  # back to tty1), launch greetd immediately instead of waiting on Type=idle,
  # and don't block boot waiting for Wi-Fi to associate.
  systemd.services.plymouth-quit.serviceConfig.ExecStart = [
    ""
    "-${config.boot.plymouth.package}/bin/plymouth quit --retain-splash"
  ];
  systemd.services.greetd.serviceConfig = {
    Type = lib.mkForce "simple";
    StandardOutput = "journal";
    StandardError = "journal";
  };
  systemd.services.NetworkManager-wait-online.enable = false;

  networking.networkmanager.enable = true;

  # LocalSend: LAN discovery (UDP multicast) and HTTP file transfer port.
  networking.firewall.allowedTCPPorts = [ 53317 ];
  networking.firewall.allowedUDPPorts = [ 53317 ];

  # Desktop: Hyprland (Wayland tiling compositor) with a minimal Quickshell
  # greetd login screen running under cage.
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
    withUWSM = false;
  };
  services.greetd = {
    enable = true;
    settings.default_session.command = "${greeterLauncher}";
  };
  environment.etc."greetd/greeter.json".text = builtins.toJSON {
    user = user.name;
    displayName = lib.head (lib.splitString " " user.fullName);
    sessionName = "Hyprland";
    sessionCommand = [ "${hyprlandSession}" ];
    sessionEnv = [
      "XDG_SESSION_TYPE=wayland"
      "XDG_CURRENT_DESKTOP=Hyprland"
    ];
  };

  # System-wide font and cursor so the greeter matches the desktop.
  fonts.packages = [
    pkgs.nerd-fonts.jetbrains-mono
    pkgs.inter
  ];

  # The greeter reads the same palette and wallpaper as the desktop; theme.py
  # updates these files on each theme switch, and the defaults seed first boot.
  system.activationScripts.greetdTheme = ''
    install -d -o root -g users -m 0775 /var/lib/greetd-theme
    rm -f /var/lib/greetd-theme/style.css
    if [ ! -e /var/lib/greetd-theme/background.jpg ] && [ ! -e /var/lib/greetd-theme/background.png ]; then
      install -o root -g users -m 0664 ${../../wallpapers/tokyo-night/0-beach-tokyo-night.jpg} /var/lib/greetd-theme/background.jpg || true
    fi
    if [ ! -e /var/lib/greetd-theme/wallpaper ]; then
      printf '%s\n' /var/lib/greetd-theme/background.jpg > /var/lib/greetd-theme/wallpaper
      chown root:users /var/lib/greetd-theme/wallpaper || true
      chmod 0664 /var/lib/greetd-theme/wallpaper || true
    fi
    if [ ! -e /var/lib/greetd-theme/theme.json ]; then
      install -o root -g users -m 0664 ${greeterDefaultTheme} /var/lib/greetd-theme/theme.json || true
    fi
  '';

  # The greeter's Reboot / Power Off pills run as the unprivileged greeter user,
  # and the desktop user may adjust battery charge thresholds via the validated
  # template unit without an interactive prompt.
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

    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          subject.user == "${user.name}" &&
          subject.local && subject.active &&
          /^battery-threshold-apply@\d{1,3}-\d{1,3}\.service$/.test(action.lookup("unit"))) {
        return polkit.Result.YES;
      }
    });
  '';

  # Portals for Hyprland: screenshots/screen sharing, Strata for Open/Save
  # dialogs (GTK as the fallback) and GTK for the rest.
  xdg.portal = {
    enable = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.strata.fileChooserPortal
    ];
    config.common = {
      default = [
        "hyprland"
        "gtk"
      ];
      "org.freedesktop.impl.portal.FileChooser" = [
        "strata"
        "gtk"
      ];
    };
  };

  # Native messaging host used by the X web app's Chromium extension to open
  # external links in the default browser (Zen).
  environment.etc."chromium/native-messaging-hosts/dev.dotfiles.webapp_links.json".source =
    webapp.nativeMessagingManifest;

  # Electron/Chromium apps run as native Wayland clients.
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # Secret Service unlocked by the login password.
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = true;
  programs.seahorse.enable = true;

  # PAM configs for the Quickshell lock screen (pam_start_confdir reads its
  # own directory, so fingerprint and password are separate conversations).
  environment.etc."quickshell/lock-pam/fingerprint.conf".text = ''
    auth required ${config.services.fprintd.package}/lib/security/pam_fprintd.so max-tries=1 timeout=300
  '';
  environment.etc."quickshell/lock-pam/password.conf".text = ''
    auth required ${pkgs.linux-pam}/lib/security/pam_unix.so
  '';
  # Backup locker, password only (home/gui/session.nix).
  security.pam.services.swaylock.fprintAuth = false;
  # Sleep waits this long for the lock. The default 5 seconds is too short if
  # the backup locker has to step in.
  services.logind.settings.Login.InhibitDelayMaxSec = 15;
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

  # Keyboard and mouse configurators: Bazecor for Dygma, Solaar for Logitech.
  # The modules also let the logged-in user talk to the devices.
  programs.bazecor.enable = true;
  programs.solaar.enable = true;

  # Rootless Podman with a Docker-compatible CLI and DNS for container networks.
  virtualisation.podman = {
    enable = true;
    dockerCompat = true;
    defaultNetwork.settings.dns_enabled = true;
  };

  # Run AppImages directly (double-click, ./App.AppImage). ArtCraft Launcher
  # installs the Craft apps as AppImages in ~/Applications.
  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  # Run ordinary Linux binaries that are not packaged for NixOS. These
  # libraries come on top of the module's own basic set.
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      libGL
      vulkan-loader
      libpulseaudio
      alsa-lib
      libxkbcommon
      wayland
      libx11
      libxcursor
      libxi
      libxrandr
    ];
  };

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

  # Restore the saved battery charge thresholds on boot (default 90-100%).
  # Threshold changes from the battery menu run battery-threshold-apply@S-E.
  systemd.services.battery-charge-thresholds = {
    description = "Restore battery charge thresholds";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-udevd.service" "power-profiles-daemon.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      StateDirectory = "battery-thresholds";
      ExecStart = "${batteryThresholdCtl}/bin/battery-threshold-ctl apply";
    };
  };

  systemd.services."battery-threshold-apply@" = {
    description = "Apply battery charge thresholds (%i)";
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "battery-thresholds";
      ExecStart = "${batteryThresholdCtl}/bin/battery-threshold-ctl set %i";
    };
  };

  # Input.
  services.libinput.enable = true;

  # Fingerprint auth (Goodix 27c6:63ac is supported by libfprint's goodixmoc).
  # Used for polkit prompts (which also back `sudo` via `run0`).
  services.fprintd = {
    enable = true;
    enablePam = false;
  };
  security.pam.services.polkit-1 = {
    fprintAuth = true;
    # Stay well inside run0's 25s D-Bus timeout so an untouched sensor falls
    # back to password instead of aborting `update` / `sudo`.
    rules.auth.fprintd.args = [
      "max-tries=1"
      "timeout=10"
    ];
  };

  # Route `sudo` through systemd's `run0` so privilege prompts go through the
  # Quickshell polkit dialog (fingerprint + password fallback) with cached auth.
  security.sudo.enable = false;
  security.run0 = {
    enable = true;
    sudo-shim.enable = true;
    persistentAuth.enable = true;
  };

  # Printing.
  services.printing.enable = true;

  # Bluetooth. Experimental enables BlueZ's advertisement monitor, which Pods
  # uses for case battery, lid state and auto-connect while AirPods are nearby.
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  hardware.bluetooth.settings.General.Experimental = true;

  # PlayStation controllers, and the interface Bluetooth input devices go through.
  boot.kernelModules = [ "uhid" "hid_playstation" ];

  # Performance / storage baselines (filesystem-specific bits live in hosts).
  services.fstrim.enable = true;
  zramSwap.enable = true;

  security.polkit.enable = true;

  programs.dconf.enable = true;
  services.gvfs.enable = true;
  # "Open file location" in other apps opens Strata.
  services.dbus.packages = [ pkgs.strata.fileManagerService ];

  environment.systemPackages = with pkgs; [
    batteryThresholdCtl
    secureBoot
    bibata-cursors
    neovim
    ghostty
    btop
    fastfetch
    dconf-editor
    opencode
    (firefox.override { extraPolicies = import ../../home/gui/firefox-policies.nix; })
    btrfs-progs
    efibootmgr
    nushell
  ];

  environment.variables.EDITOR = "nvim";

  # Keep the store tidy and make `nh os switch` / `update` fast.
  programs.nh = {
    enable = true;
    flake = "/home/${user.name}/nixos";
    clean = {
      enable = true;
      extraArgs = "--keep-since 14d --keep 5";
    };
  };
}
