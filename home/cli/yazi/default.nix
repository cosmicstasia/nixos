# Yazi: real settings from chezmoi dot_config/yazi. yazi.toml/keymap.toml are
# parsed into programs.yazi so home-manager writes them; the three plugins
# are vendored at the revs package.toml pinned (mount bb758e2, duckdb
# 3f8c863, split-tabs d0531f4) instead of `ya pkg install`.
{ lib, pkgs, ... }:
{
  programs.yazi = {
    enable = true;
    enableZshIntegration = true;
    enableNushellIntegration = true;
    shellWrapperName = "y"; # was the y() function in .zshrc / yazi.nu
    settings = builtins.fromTOML (builtins.readFile ./config/yazi.toml);
    keymap = builtins.fromTOML (builtins.readFile ./config/keymap.toml);
    initLua = ./config/init.lua;
    plugins = {
      duckdb = ./config/plugins/duckdb.yazi;
      mount = ./config/plugins/mount.yazi;
      split-tabs = ./config/plugins/split-tabs.yazi;
    };
  };

  # Previewers/openers the config calls.
  home.packages =
    with pkgs;
    [
      duckdb
      file
      ffmpegthumbnailer
      poppler-utils
    ]
    ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ udisks ];
}
