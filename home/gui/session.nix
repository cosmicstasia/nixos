# Desktop session defaults for GNOME.
{ config, pkgs, lib, ... }:
{
  dconf.settings."org/gnome/desktop/interface" = {
    # GNOME/libadwaita apps follow dark preference.
    color-scheme =
      if (config.stylix.polarity or "dark") == "light" then "prefer-light" else "prefer-dark";
    icon-theme = if (config.stylix.polarity or "dark") == "light" then "Papirus-Light" else "Papirus-Dark";
    cursor-theme = "Bibata-Modern-Ice";
    cursor-size = 24;
  };

  home.sessionVariables = {
    XCURSOR_THEME = "Bibata-Modern-Ice";
    XCURSOR_SIZE = "24";
  };

  # Center new windows, so the Quickshell launcher opens mid-screen.
  dconf.settings."org/gnome/mutter".center-new-windows = true;

  # Night light in the evening.
  dconf.settings."org/gnome/settings-daemon/plugins/color" = {
    night-light-enabled = true;
    night-light-schedule-automatic = false;
    night-light-schedule-from = 19.0;
    night-light-schedule-to = 7.0;
    night-light-temperature = lib.hm.gvariant.mkUint32 4000;
  };

  xdg.userDirs = {
    enable = true;
    createDirectories = true;
  };

  # Default apps.
  xdg.mimeApps = {
    enable = true;
    defaultApplications =
      let
        browser = "zen-beta.desktop";
        images = "org.gnome.Loupe.desktop";
        video = "mpv.desktop";
      in
      {
        "text/html" = browser;
        "x-scheme-handler/http" = browser;
        "x-scheme-handler/https" = browser;
        "x-scheme-handler/about" = browser;
        "x-scheme-handler/unknown" = browser;
        "application/pdf" = "org.gnome.Evince.desktop";
        "inode/directory" = "org.gnome.Nautilus.desktop";
        "text/plain" = "nvim.desktop";
        "image/png" = images;
        "image/jpeg" = images;
        "image/gif" = images;
        "image/webp" = images;
        "image/svg+xml" = images;
        "video/mp4" = video;
        "video/webm" = video;
        "video/x-matroska" = video;
        "audio/mpeg" = video;
        "audio/flac" = video;
      };
  };

  programs.mpv.enable = true;

  home.packages = with pkgs; [
    libnotify
  ];
}
