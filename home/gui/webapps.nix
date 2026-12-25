# Web app launcher entries: frameless Chromium app windows that tile.
{ pkgs, ... }:
let
  webapp = pkgs.callPackage ../../pkgs/webapp.nix { };
in
{
  home.packages = [ webapp ];

  xdg.desktopEntries = {
    x-webapp = {
      name = "X";
      genericName = "X Web App";
      comment = "Open X in a frameless app window";
      exec = "${webapp}/bin/webapp x-webapp https://x.com/";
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

    notion-webapp = {
      name = "Notion";
      genericName = "Notion Web App";
      comment = "Open Notion in a frameless app window";
      exec = "${webapp}/bin/webapp notion-webapp https://www.notion.so/";
      icon = "notion";
      terminal = false;
      categories = [
        "Office"
        "Network"
      ];
      settings = {
        StartupNotify = "true";
        StartupWMClass = "notion-webapp";
        Keywords = "notion;notes;docs;wiki;webapp;";
      };
    };
  };
}
