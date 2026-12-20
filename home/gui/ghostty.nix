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
      # Same feel as kitty: breathing room, beam cursor, deep scrollback.
      window-padding-x = 10;
      window-padding-y = 10;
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
          # Follow GNOME's light/dark appearance (org.gnome.desktop.interface
          # color-scheme) and the Adwaita palette.
          theme = "light:Adwaita,dark:Adwaita Dark";
          window-theme = "auto";
          # GNOME's default monospace font (monospace-font-name).
          font-family = "Adwaita Mono";
          font-size = 11;
        }
    );
  };
}
