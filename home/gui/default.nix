# Desktop home: terminals, GUI apps, editor GUIs.
{ pkgs, ... }:
{
  imports = [
    ../options.nix
    ./kitty.nix
    ./ghostty.nix
    ./rex.nix
    ./emacs.nix
    ./session.nix
  ];

  dotfiles.gui = true;

  home.sessionVariables.TERMINAL = "ghostty";

  fonts.fontconfig.enable = true;
  home.packages = with pkgs; [
    nerd-fonts.hack
    fira-code
  ];
}
