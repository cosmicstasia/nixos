# Desktop home: Hyprland + Quickshell, terminals, GUI apps, editor GUIs.
{ pkgs, zenBrowser, ... }:
{
  imports = [
    ../options.nix
    ./kitty.nix
    ./ghostty.nix
    ./rex.nix
    ./emacs.nix
    ./session.nix
    ./hyprland.nix
    ./desktop-shell.nix
    ./t3code.nix
    ./icons.nix
    ./wallpapers.nix
    ./theme.nix
    ./restic-tray.nix
  ];

  dotfiles.gui = true;

  # Minecraft launcher.
  programs.prismlauncher.enable = true;

  # Dictation daemon; ALT+SPACE is bound to `superwhisper record` in Hyprland.
  services.superwhisper.enable = true;

  home.sessionVariables.TERMINAL = "ghostty";

  fonts.fontconfig.enable = true;

  home.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    fira-code
    papirus-icon-theme
    bibata-cursors

    # Standalone desktop apps kept from the GNOME setup.
    nautilus
    loupe
    evince

    # Screenshot annotation: Gradia.
    gradia

    # T3 Code desktop app + `t3` CLI.
    t3code

    # Zen Browser (from the zen-browser flake input).
    zenBrowser

    # Weather app.
    mousam

    # Signal Desktop.
    signal-desktop

    # AirDrop-style local file transfer.
    localsend

    # Hermes Desktop (prebuilt AppImage).
    (callPackage ../../pkgs/hermes-desktop.nix { })
  ];
}
