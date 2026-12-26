# Quickshell desktop shell (bar, launcher, notifications, OSD, polkit prompt,
# power menu, keybind cheat sheet), its lock screen (config "lock") and the
# short-lived restart cover (config "cover").
{ config, lib, pkgs, ... }:
let
  restartCover = pkgs.callPackage ../../pkgs/quickshell-restart-cover.nix { };
  clockResync = pkgs.callPackage ../../pkgs/quickshell-clock-resync.nix { };
in
{
  programs.quickshell = {
    enable = true;
    configs = {
      main = ./quickshell/main;
      lock = ./quickshell/lock;
      cover = ./quickshell/cover;
    };
    activeConfig = "main";
    systemd = {
      enable = true;
      target = "hyprland-session.target";
    };
  };

  # `gio open` for files opened from the launcher, plus the small shell
  # handoff helpers used by the service units below.
  home.packages = [
    pkgs.glib
    restartCover
    clockResync
  ];

  systemd.user.services.quickshell = {
    Unit = {
      # The unit itself never changes, so without this `update` would leave the
      # old bar and launcher running.
      X-Restart-Triggers = [
        "${./quickshell/main}"
        "${./quickshell/cover}"
      ];
      # Stop Quickshell cleanly when Hyprland exits so it doesn't crash-loop
      # against a dead Wayland socket and hit systemd's start-limit on re-login.
      PartOf = [ "hyprland-session.target" ];
      StartLimitIntervalSec = 0;
    };
    Service = {
      # Hold a still of each output over the desktop while the service swaps
      # (ExecStop starts the cover before the main process is stopped; the
      # helper itself skips logout/shutdown/manual stop and only covers a
      # restart job).
      ExecStop = "${restartCover}/bin/quickshell-restart-cover start";
      # Restarting Quickshell must not kill apps it launched (browser, terminals).
      # The setsid'd cover is also intentionally outside this kill.
      KillMode = "process";
      # An app the kernel kills for memory must not take the shell with it.
      OOMPolicy = "continue";
      # Never let a stuck stop delay logout/shutdown; the helper itself is
      # bounded by its 2s wait for the cover.
      TimeoutStopSec = "5s";
      RestartSec = "1s";
    };
  };

  # OnClockChange=yes uses a timerfd cancelled by the kernel when CLOCK_REALTIME
  # jumps against CLOCK_MONOTONIC (resume from suspend, NTP step, manual clock
  # change); OnTimezoneChange=yes catches /etc/localtime replacement. No
  # polling process is needed.
  systemd.user.services.quickshell-clock-resync = {
    Unit = {
      Description = "Resync the bar clock after the system clock jumps";
      PartOf = [ "hyprland-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${clockResync}/bin/quickshell-clock-resync";
    };
  };

  systemd.user.timers.quickshell-clock-resync = {
    Unit = {
      Description = "Watch for system clock or timezone changes";
      PartOf = [ "hyprland-session.target" ];
    };
    Timer = {
      OnClockChange = true;
      OnTimezoneChange = true;
      Unit = "quickshell-clock-resync.service";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };
}
