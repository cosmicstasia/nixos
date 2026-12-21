# Ghostty, borderless on Hyprland (no titlebar, no client-side decoration),
# with the dynamic theme engine palette and JetBrains Mono.
# - NixOS: package from nixpkgs.
# - macOS: the app comes from the Homebrew cask (package = null); her Mac
#   look (14pt, 0.90 opacity) is set here.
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
  programs.ghostty = {
    enable = true;
    package = lib.mkIf darwin null;
    enableZshIntegration = true;
    settings = {
      command = "${zsh} --login";
      confirm-close-surface = false;
      # No titlebar or window border; Hyprland draws only its own 2px border.
      window-decoration = "none";
      # Keep a little breathing room between the prompt and the window edge.
      window-padding-x = 8;
      window-padding-y = 1;
      window-padding-balance = true;
      cursor-style = "bar";
      scrollback-limit = 20000000;
      # kitty's hsplit/vsplit = new pane below/right.
      keybind =
        if darwin then
          [
            "cmd+d=new_split:down"
            "cmd+shift+d=new_split:right"
          ]
        else
          [
            "ctrl+shift+d=new_split:down"
            "ctrl+shift+alt+d=new_split:right"
          ];
    }
    // (
      if darwin then
        {
          font-size = 14;
          background-opacity = 0.9;
        }
      else
        {
          # Fallback palette; the theme engine's palette overrides it via
          # config-file when present.
          theme = "light:Adwaita,dark:Adwaita Dark";
          config-file = "?${config.home.homeDirectory}/.config/ghostty/theme.conf";
          window-theme = "auto";
          font-family = "JetBrainsMono Nerd Font";
          font-size = 11;
        }
    );
  };
}
