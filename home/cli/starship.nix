# Starship prompt: the base config is ./starship.toml (rendered from the
# Catppuccin branch), and the theme engine rewrites its palette into
# ~/.config/starship.toml whenever the desktop theme changes.
{ ... }:
{
  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    enableNushellIntegration = true;
  };
}
