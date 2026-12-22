# Zed, configured entirely from Nix (settings.json is read-only; change it
# here). `theme` writes ~/.config/zed/themes/desktop.json, which Zed reloads
# live; light/dark follows the system colour scheme the theme engine sets.
{ pkgs, ... }:
{
  programs.zed-editor = {
    enable = true;
    mutableUserSettings = false;

    # Downloaded on first start.
    extensions = [
      "nix"
      "toml"
      "lua"
      "dockerfile"
    ];

    # Zed prefers tools on its PATH over downloading its own builds, which
    # are generic Linux binaries that NixOS can't run.
    extraPackages = with pkgs; [
      nodejs_24
      nixd
      nixfmt
      rust-analyzer
      gopls
      clang-tools
      lua-language-server
      basedpyright
      ruff
      package-version-server
    ];

    userSettings = {
      theme = {
        mode = "system";
        dark = "Desktop Dark";
        light = "Desktop Light";
      };
      buffer_font_family = "JetBrainsMono Nerd Font";
      buffer_font_size = 13;
      ui_font_size = 15;
      auto_update = false;
      autosave.after_delay.milliseconds = 1000;
      load_direnv = "shell_hook";
      terminal = {
        font_family = "JetBrainsMono Nerd Font";
        shell.program = "zsh";
      };
      languages.Nix = {
        tab_size = 2;
        language_servers = [
          "nixd"
          "!nil"
        ];
        formatter.external.command = "nixfmt";
        format_on_save = "off";
      };
    };
  };
}
