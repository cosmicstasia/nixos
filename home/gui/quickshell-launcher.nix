# Quickshell Spotlight-style launcher. Runs as a small GNOME Wayland floating
# window (Mutter has no wlr-layer-shell); GNOME's Ctrl+Space custom shortcut
# toggles it over Quickshell's IPC.
{ pkgs, ... }:
let
  qs = "${pkgs.quickshell}/bin/qs";
in
{
  xdg.configFile."quickshell/launcher".source = ./quickshell/launcher;

  home.packages = [
    pkgs.quickshell
    pkgs.wl-clipboard
  ];

  systemd.user.services.quickshell-launcher = {
    Unit = {
      Description = "Quickshell launcher";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${qs} -c launcher";
      Restart = "on-failure";
      RestartSec = "2";
      Environment = [
        "QT_QPA_PLATFORM=wayland"
        "QT_WAYLAND_DISABLE_WINDOWDECORATION=1"
        "QS_APP_ID=quickshell-launcher"
      ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
