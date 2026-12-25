# Desktop home: Hyprland + Quickshell, terminals, GUI apps, editor GUIs.
{ pkgs, zenBrowser, grokBot, ... }:
{
  imports = [
    ../options.nix
    ./kitty.nix
    ./ghostty.nix
    ./rex.nix
    ./emacs.nix
    ./hermes.nix
    ./fileindex.nix
    ./zed.nix
    ./vscode.nix
    ./session.nix
    ./hyprland.nix
    ./desktop-shell.nix
    ./t3code.nix
    ./webapps.nix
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

  # AirPods daemon + CLI; the Quickshell bar widget reads its status file and
  # controls listening modes through `pods set`.
  services.pods.enable = true;
  # Our bar has its own AirPods widget, so don't add a duplicate tray icon.
  xdg.configFile."systemd/user/podsd.service.d/bar.conf".text = ''
    [Service]
    Environment=PODS_TRAY=0
  '';

  home.sessionVariables.TERMINAL = "ghostty";

  fonts.fontconfig.enable = true;

  home.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    fira-code
    papirus-icon-theme
    bibata-cursors

    # Standalone desktop apps.
    strata
    loupe
    evince
    libreoffice

    # Screenshot annotation: Gradia.
    gradia

    # T3 Code desktop app + `t3` CLI.
    t3code

    # Zen Browser (from the zen-browser flake input).
    (zenBrowser.override { extraPolicies = import ./firefox-policies.nix; })

    # Weather app.
    mousam

    # Signal Desktop.
    signal-desktop

    # AirDrop-style local file transfer.
    localsend

    # Grok Bot desktop (official Linux build).
    grokBot

    # Notion desktop app (official Linux build).
    (callPackage ../../pkgs/notion-desktop.nix { })

    # Google Calendar CLI (backs the Quickshell calendar popup).
    gcalcli

    (callPackage ../../pkgs/artcraft-launcher.nix { })

    # Minimize-to-dock helper used by SUPER+M.
    (callPackage ../../pkgs/window-minimize.nix { })
  ];
}
