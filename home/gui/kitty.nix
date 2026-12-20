# Port of dot_config/kitty/kitty.conf.tmpl.
# - macOS: her own look (noctalia theme, 14pt, 0.90 opacity) + cmd keymaps.
# - NixOS desktop: Stylix supplies colours/font/opacity + ctrl+shift
#   keymaps, 12pt.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  darwin = pkgs.stdenv.hostPlatform.isDarwin;
  zsh = "${config.programs.zsh.package}/bin/zsh";
in
{
  programs.kitty = {
    enable = true;
    # macOS: kitty.app comes from the Homebrew cask; HM only writes config.
    package = lib.mkIf darwin null;
    settings = {
      editor = "nvim";
      confirm_os_window_close = 0;
      shell = "${zsh} --login";
      font_family = "JetBrainsMono Nerd Font";
      # Same feel as ghostty: breathing room, beam cursor, no bell, no
      # title bar (mango draws the border), slanted tabs.
      window_padding_width = 10;
      cursor_shape = "beam";
      cursor_blink_interval = "0.6";
      enable_audio_bell = "no";
      scrollback_lines = 20000;
      tab_bar_edge = "top";
      tab_bar_style = "powerline";
      tab_powerline_style = "slanted";
      hide_window_decorations = if darwin then "titlebar-only" else "yes";
    }
    // (
      if darwin then
        {
          font_size = "14.0";
          draw_minimal_borders = "yes";
          inactive_text_alpha = "0.7";
          background_opacity = lib.mkDefault "0.90";
          macos_titlebar_color = "background";
        }
      else
        {
          font_size = lib.mkDefault "12";
        }
    );
    keybindings =
      if darwin then
        {
          "f11" = "toggle_fullscreen";
          "cmd+c" = "copy_to_clipboard";
          "cmd+v" = "paste_from_clipboard";
          "cmd+w" = "close_window";
          "cmd+shift+n" = "new_os_window";
          "cmd+d" = "launch --location=hsplit --cwd=current";
          "cmd+shift+d" = "launch --location=vsplit --cwd=current";
        }
      else
        {
          "f11" = "toggle_fullscreen";
          "ctrl+shift+c" = "copy_to_clipboard";
          "ctrl+shift+v" = "paste_from_clipboard";
          "ctrl+shift+w" = "close_window";
          "ctrl+shift+enter" = "new_os_window";
          "ctrl+shift+d" = "launch --location=hsplit --cwd=current";
          "ctrl+shift+alt+d" = "launch --location=vsplit --cwd=current";
        };
    extraConfig = if darwin then "include themes/noctalia.conf" else "include theme.conf";
  };

  xdg.configFile."kitty/themes/noctalia.conf" = lib.mkIf darwin {
    source = ./kitty-themes/noctalia.conf;
  };
}
