# Ghostty, configured to match kitty (./kitty.nix): zsh login shell, no
# close prompt, the same split keys. She never tracked a Ghostty config in
# chezmoi, so this is a fresh one.
# - NixOS: package from nixpkgs; Stylix sets colours, font and size.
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
      # Same feel as kitty: breathing room, beam cursor, no title bar on
      # Linux (mango draws the border).
      window-padding-x = 10;
      window-padding-y = 10;
      window-padding-balance = true;
      cursor-style = "bar";
      scrollback-limit = 20000000;
      window-decoration = if darwin then "auto" else "none";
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
    // lib.optionalAttrs darwin {
      font-size = 14;
      background-opacity = 0.9;
    };
  };
}
