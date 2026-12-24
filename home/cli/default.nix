# Headless CLI home: everything that works over SSH with no display.
# Imported by the server flake AND the client flake. Must never pull GUI
# packages; GUI lives in ../gui.
{ lib, ... }:
{
  imports = [
    ../options.nix
    ./zsh
    ./git.nix
    ./ssh.nix
    ./starship.nix
    ./tmux
    ./zellij.nix
    ./neovim
    ./helix
    ./yazi
    ./atuin.nix
    ./direnv.nix
    ./packages.nix
    ./nushell
    ./herdr
    ./agents
    ./btop.nix
    ./nix-index.nix
    ./attic.nix
  ];

  programs.home-manager.enable = true;
  xdg.enable = true;

  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
  };
  home.sessionPath = [
    "$HOME/.local/bin"
    "$HOME/.cargo/bin"
    "$HOME/.bun/bin"
    "$HOME/.herdr-projects/data/bin"
  ];
}
