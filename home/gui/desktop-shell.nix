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

  # Restarting Quickshell must not kill apps it launched (browser, terminals).
  systemd.user.services.quickshell.Service.KillMode = "process";
}
