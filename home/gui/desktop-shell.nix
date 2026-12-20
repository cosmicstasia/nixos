# Quickshell desktop shell (bar, launcher, notifications, OSD, polkit prompt,
# power menu, keybind cheat sheet) and the hyprlock lock screen.
{ config, lib, pkgs, ... }:
{
  programs.quickshell = {
    enable = true;
    configs.main = ./quickshell/main;
    activeConfig = "main";
    systemd = {
      enable = true;
      target = "hyprland-session.target";
    };
  };

  programs.hyprlock = {
    enable = true;
    settings = {
      source = "${config.xdg.configHome}/hypr/theme.conf";
      general = {
        hide_cursor = true;
        ignore_empty_input = true;
      };
      background = {
        blur_passes = 3;
        blur_size = 7;
        brightness = 0.75;
      };
      input-field = {
        size = "320, 52";
        outline_thickness = 2;
        rounding = 6;
        dots_size = 0.25;
        dots_spacing = 0.3;
        fade_on_empty = false;
        placeholder_text = "<i>Password…</i>";
        font_family = "JetBrainsMono Nerd Font";
        position = "0, -110";
        halign = "center";
        valign = "center";
        inner_color = "$theme_surface";
        outer_color = "$theme_accent";
        font_color = "$theme_fg";
        check_color = "$theme_accent";
        fail_color = "$theme_urgent";
      };
      label = [
        {
          text = "$TIME";
          font_size = 104;
          font_family = "JetBrainsMono Nerd Font";
          color = "$theme_fg";
          position = "0, 140";
          halign = "center";
          valign = "center";
        }
        {
          text = ''cmd[update:60000] date +"%A, %-d %B"'';
          font_size = 22;
          font_family = "JetBrainsMono Nerd Font";
          color = "$theme_accent";
          position = "0, 40";
          halign = "center";
          valign = "center";
        }
      ];
    };
  };
}
