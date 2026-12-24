# X web app shortcut (also bound to SUPER+Shift+X in Hyprland).
{ pkgs, ... }:
let
  xWebapp = pkgs.callPackage ../../pkgs/x-webapp.nix { };
in
{
  home.packages = [ xWebapp ];

  xdg.desktopEntries.x-webapp = {
    name = "X";
    genericName = "X Web App";
    comment = "Open X in a fullscreen kiosk window";
    exec = "${xWebapp}/bin/x-webapp";
    icon = "twitter-x";
    terminal = false;
    categories = [
      "Network"
      "WebBrowser"
    ];
    settings = {
      StartupNotify = "true";
      StartupWMClass = "x-webapp";
      Keywords = "x;twitter;webapp;";
    };
  };
}
