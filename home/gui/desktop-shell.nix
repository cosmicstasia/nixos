# Quickshell desktop shell (bar, launcher, notifications, OSD, polkit prompt,
# power menu, keybind cheat sheet) and its lock screen (config "lock").
{ config, lib, pkgs, ... }:
{
  programs.quickshell = {
    enable = true;
    configs = {
      main = ./quickshell/main;
      lock = ./quickshell/lock;
    };
    activeConfig = "main";
    systemd = {
      enable = true;
      target = "hyprland-session.target";
    };
  };

  systemd.user.services.quickshell = {
    Unit = {
      # Stop Quickshell cleanly when Hyprland exits so it doesn't crash-loop
      # against a dead Wayland socket and hit systemd's start-limit on re-login.
      PartOf = [ "hyprland-session.target" ];
      StartLimitIntervalSec = 0;
    };
    Service = {
      # Restarting Quickshell must not kill apps it launched (browser, terminals).
      KillMode = "process";
      RestartSec = "1s";
    };
  };
}
