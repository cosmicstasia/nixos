# Desktop home: terminals, GUI apps, editor GUIs.
{ pkgs, zenBrowser, ... }:
{
  imports = [
    ../options.nix
    ./kitty.nix
    ./ghostty.nix
    ./rex.nix
    ./emacs.nix
    ./session.nix
    ./t3code.nix
    ./quickshell-launcher.nix
    ./icons.nix
    ./wallpapers.nix
    ./theme.nix
    ./restic-tray.nix
  ];

  dotfiles.gui = true;

  # Minecraft launcher.
  programs.prismlauncher.enable = true;

  home.sessionVariables.TERMINAL = "ghostty";

  fonts.fontconfig.enable = true;

  # GNOME extensions: the set Bluefin ships, plus Tiling Shell and Tailscale.
  home.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    fira-code
    papirus-icon-theme
    bibata-cursors

    # Screenshot annotation: Gradia app + Gradia Capture extension.
    gradia
    (callPackage ../../pkgs/gradia-capture.nix { })

    # T3 Code desktop app + `t3` CLI.
    t3code

    # Zen Browser (from the zen-browser flake input).
    zenBrowser

    # Weather app (replaces GNOME Weather).
    mousam

    # Signal Desktop.
    signal-desktop

    # Extension Manager (replaces GNOME Extensions).
    gnome-extension-manager

    # Hermes Desktop (prebuilt AppImage).
    (callPackage ../../pkgs/hermes-desktop.nix { })

    gnomeExtensions.appindicator
    gnomeExtensions.blur-my-shell
    gnomeExtensions.caffeine
    gnomeExtensions.dash-to-dock
    gnomeExtensions.gsconnect
    gnomeExtensions.logo-menu
    gnomeExtensions.tiling-shell
    gnomeExtensions.tailscale-qs
    (callPackage ../../pkgs/quickshell-hide.nix { })
  ];

  dconf.settings = {
    "org/gnome/shell" = {
      disable-user-extensions = false;
      # Show "Log Out" in the power menu even with a single user.
      always-show-log-out = true;
      # Pinned defaults: Files, Zen, Ghostty, T3 Code.
      favorite-apps = [
        "org.gnome.Nautilus.desktop"
        "zen-beta.desktop"
        "com.mitchellh.ghostty.desktop"
        "t3code.desktop"
      ];
      enabled-extensions = [
        "appindicatorsupport@rgcjonas.gmail.com"
        "blur-my-shell@aunetx"
        "caffeine@patapon.info"
        "dash-to-dock@micxgx.gmail.com"
        "gradia-integration@alexandervanhee.github.io"
        "gsconnect@andyholmes.github.io"
        "logomenu@aryan_k"
        "tilingshell@ferrarodomenico.com"
        "tailscale-gnome-qs@tailscale-qs.github.io"
        "quickshell-hide@anastasia.local"
      ];
    };

    # Bluefin's Dash to Dock defaults, with intelligent autohide.
    "org/gnome/shell/extensions/dash-to-dock" = {
      dock-fixed = false;
      autohide = true;
      intellihide = true;
      intellihide-mode = "FOCUS_APPLICATION_WINDOWS";
      custom-theme-shrink = true;
      disable-overview-on-startup = true;
      transparency-mode = "DYNAMIC";
      animation-time = 0.15;
      background-color = "rgb(40,40,40)";
      background-opacity = 0.8;
      custom-background-color = true;
      customize-alphas = true;
      max-alpha = 0.8;
      min-alpha = 0.5;
      running-indicator-style = "DOTS";
      apply-custom-theme = true;
    };

    # Quickshell launcher (Super+Space; GNOME's input-source switcher is
    # unbound below so it doesn't fight for the shortcut).
    "org/gnome/settings-daemon/plugins/media-keys" = {
      custom-keybindings = [
        "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/quickshell-launcher/"
      ];
    };
    "org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/quickshell-launcher" = {
      name = "Quickshell Launcher";
      command = "${pkgs.quickshell}/bin/qs -c launcher ipc call launcher toggle";
      binding = "<Super>space";
    };
    "org/gnome/desktop/wm/keybindings" = {
      switch-input-source = [ ];
      toggle-fullscreen = [ "F11" ];
    };

    # Blur the GNOME calendar and quick settings popovers (Blur My Shell's
    # popup blur; Bluefin ships it off by default).
    "org/gnome/shell/extensions/blur-my-shell/popup" = {
      blur = true;
      blur-calendar = true;
      blur-quick-settings = true;
    };
  };
}
