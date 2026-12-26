# Wayland desktop session services for Hyprland.
{ config, lib, pkgs, ... }:
let
  lockScreen = pkgs.callPackage ../../pkgs/lock-screen.nix { };
  lock = "${lockScreen}/bin/lock-screen";
  clockResync = pkgs.callPackage ../../pkgs/quickshell-clock-resync.nix { };
  wlopmExe = "${pkgs.wlopm}/bin/wlopm";
  omasnap = pkgs.callPackage ../../pkgs/omasnap.nix { };
  screenshot = pkgs.callPackage ../../pkgs/screenshot.nix { inherit omasnap; };
  screenrec = pkgs.callPackage ../../pkgs/screenrec.nix { };
  reminder = pkgs.callPackage ../../pkgs/reminder.nix { };
  wifiQr = pkgs.callPackage ../../pkgs/wifi-qr.nix { };
  clipboardCtl = pkgs.callPackage ../../pkgs/clipboard-ctl.nix { };
  networkPanelCtl = pkgs.callPackage ../../pkgs/network-panel-ctl.nix { };
  monitorCtl = pkgs.callPackage ../../pkgs/monitor-ctl.nix { };
  speedtestStream = pkgs.callPackage ../../pkgs/speedtest-stream.nix { };
  remoteSessionStatus = pkgs.callPackage ../../pkgs/remote-session-status.nix { };
  worldClockProbe = pkgs.callPackage ../../pkgs/world-clock.nix { };
  agentUsage = pkgs.callPackage ../../pkgs/agent-usage.nix { };
  resticTimeMachine = pkgs.callPackage ../../pkgs/restic-time-machine.nix { };
  nightLightSunrise = "07:00";
  nightLightSunset = "19:30";
  nightLightTemp = 4000;
  nightLight = pkgs.callPackage ../../pkgs/night-light.nix {
    sunrise = nightLightSunrise;
    sunset = nightLightSunset;
    temperature = nightLightTemp;
  };
in
lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
  # Clipboard history (SUPER+SHIFT+V opens the clipboard overlay).
  services.cliphist = {
    enable = true;
    allowImages = true;
  };

  # Idle: lock after 5 min, screens off after 6, suspend after 30. Always
  # lock before sleep (lid close included) and wait for the lock surface to
  # cover every output before letting suspend proceed.
  services.hypridle = {
    enable = true;
    systemdTarget = "hyprland-session.target";
    settings = {
      general = {
        lock_cmd = lock;
        before_sleep_cmd = "${lock} --wait";
        # Re-arm the lock screen's auth/clock state and the bar clock before
        # lighting outputs.
        after_sleep_cmd = "${lock} --resume || true; ${clockResync}/bin/quickshell-clock-resync || true; ${wlopmExe} --on '*'";
        # Wait until the Wayland session is actually locked before sleeping.
        inhibit_sleep = 3;
      };
      listener = [
        {
          timeout = 300;
          on-timeout = "${lock}";
        }
        {
          timeout = 360;
          on-timeout = "${wlopmExe} --off '*'";
          on-resume = "${wlopmExe} --on '*'";
        }
        {
          timeout = 1800;
          on-timeout = "${pkgs.systemd}/bin/systemctl suspend";
        }
      ];
    };
  };

  # Night light in the evening. The warm override unit is started on demand
  # by `night-light` when the indicator or Quick Settings toggles it on
  # outside the sunrise/sunset schedule.
  services.wlsunset = {
    enable = true;
    systemdTarget = "hyprland-session.target";
    sunrise = nightLightSunrise;
    sunset = nightLightSunset;
    temperature.night = nightLightTemp;
  };
  systemd.user.services.wlsunset-warm = {
    Unit = {
      Description = "Warm night light override";
      PartOf = [ "hyprland-session.target" ];
      # Only one client may own the gamma ramps; starting either unit stops
      # the other.
      Conflicts = [ "wlsunset.service" ];
      After = [ "hyprland-session.target" "wlsunset.service" ];
    };
    Service = {
      # wlsunset requires the high temperature to be strictly above the low
      # one; a one-kelvin difference keeps the override effectively fixed at
      # the night temperature all day.
      ExecStart = "${pkgs.wlsunset}/bin/wlsunset -S00:00 -s23:59 -t${toString (nightLightTemp - 1)} -T${toString nightLightTemp} -g1.0";
      Restart = "on-failure";
      RestartSec = "2";
    };
  };
  # Manual overrides last until the next sunrise or sunset.
  systemd.user.services.night-light-auto = {
    Unit.Description = "Return the night light to its schedule";
    Service = {
      Type = "oneshot";
      ExecStart = "${nightLight}/bin/night-light auto";
    };
  };
  systemd.user.timers.night-light-auto = {
    Unit = {
      Description = "End night light overrides at sunrise and sunset";
      PartOf = [ "hyprland-session.target" ];
    };
    Timer = {
      OnCalendar = [ nightLightSunrise nightLightSunset ];
      AccuracySec = "5s";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };

  # Plugged-in USB drives mount themselves.
  services.udiskie = {
    enable = true;
    automount = true;
    notify = true;
    tray = "never";
  };

  xdg.userDirs = {
    enable = true;
    createDirectories = true;
  };

  # Default apps.
  # xdg-desktop-portal reads portals.conf at startup; restart it on switch so
  # backend changes (such as Strata's FileChooser) apply without re-login.
  home.activation.restartXdgDesktopPortal = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${pkgs.systemd}/bin/systemctl --user try-restart xdg-desktop-portal.service \
      >/dev/null 2>&1 || true
  '';

  xdg.mimeApps = {
    enable = true;
    defaultApplications =
      let
        browser = "zen-beta.desktop";
        editor = "org.neovim.nvim.desktop";
        images = "org.gnome.Loupe.desktop";
        video = "mpv.desktop";
      in
      {
        "text/html" = browser;
        "x-scheme-handler/http" = browser;
        "x-scheme-handler/https" = browser;
        "x-scheme-handler/about" = browser;
        "x-scheme-handler/unknown" = browser;
        "application/pdf" = "org.gnome.Evince.desktop";
        "inode/directory" = "io.github.lgse.Strata.desktop";
        "text/plain" = editor;
        "text/markdown" = editor;
        "application/json" = editor;
        "application/toml" = editor;
        "application/yaml" = editor;
        "application/x-shellscript" = editor;
        "image/png" = images;
        "image/jpeg" = images;
        "image/gif" = images;
        "image/webp" = images;
        "image/svg+xml" = images;
        "video/mp4" = video;
        "video/webm" = video;
        "video/x-matroska" = video;
        "audio/mpeg" = video;
        "audio/flac" = video;
      };
  };

  programs.mpv.enable = true;

  home.packages = with pkgs; [
    lockScreen
    omasnap
    screenshot
    screenrec
    reminder
    wifiQr
    clipboardCtl
    networkPanelCtl
    monitorCtl
    speedtestStream
    remoteSessionStatus
    worldClockProbe
    agentUsage
    resticTimeMachine
    nightLight
    grim
    slurp
    wl-clipboard
    cliphist
    wf-recorder
    wlopm
    brightnessctl
    playerctl
    bluetui
    libnotify
  ];
}
