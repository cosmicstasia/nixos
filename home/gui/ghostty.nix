# Ghostty, set up to look native on GNOME: client-side Adwaita titlebar,
# Adwaita colours that follow the GNOME light/dark preference, the GNOME
# monospace font (Adwaita Mono 11), and GNOME-style tabs in the headerbar.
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
      # Tight, even padding that doesn't eat half the window on HiDPI.
      window-padding-x = 1;
      window-padding-y = 1;
      window-padding-balance = true;
      cursor-style = "bar";
      scrollback-limit = 20000000;
      # kitty's hsplit/vsplit = new pane below/right.
      keybind =
        if darwin then
          [
            "f11=toggle_fullscreen"
            "cmd+d=new_split:down"
            "cmd+shift+d=new_split:right"
          ]
        else
          [
            "f11=toggle_fullscreen"
            "ctrl+shift+d=new_split:down"
            "ctrl+shift+alt+d=new_split:right"
          ];
    }
    // (
      if darwin then
        {
          window-decoration = "auto";
          font-size = 14;
          background-opacity = 0.9;
        }
      else
        {
          # GNOME uses client-side Adwaita decorations; "server" is not
          # supported by mutter.
          window-decoration = "client";
          # Tabs live in the headerbar, the way GNOME Console does it.
          gtk-titlebar-style = "tabs";
          gtk-tabs-location = "top";
          gtk-wide-tabs = true;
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
