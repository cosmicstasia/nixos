{ pkgs, ... }:

{
  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    neovim
    git
    ghostty
    wget
    curl
    btop
    fastfetch
    gnome-tweaks
    dconf-editor
    opencode
    firefox
    btrfs-progs
    nushell
  ];

  environment.variables.EDITOR = "nvim";
}
