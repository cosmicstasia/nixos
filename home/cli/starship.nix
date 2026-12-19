# Port of dot_config/starship.toml.tmpl. The settings are the rendered
# Catppuccin branch (Catppuccin Mocha palette), parsed from TOML so the
# file stays diffable against the chezmoi source.
{ config, lib, ... }:
{
  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    enableNushellIntegration = true;
    # Her palette names (mauve, peach, overlay1...) stay; their colours
    # follow the active theme (identity under Catppuccin Mocha).
    settings =
      let
        toml = builtins.fromTOML (builtins.readFile ./starship.toml);
      in
      toml
      // {
        palettes.catppuccin_mocha = lib.mapAttrs (
          _: config.lib.dotfiles.recolor
        ) toml.palettes.catppuccin_mocha;
      };
  };
}
