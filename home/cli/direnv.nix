# Per-project dev environments: `use flake` in a project's .envrc loads its
# devShell (cached by nix-direnv, so re-entering a dir is instant). See
# server/templates/direnv and the devShells the server flake exports.
{ ... }:
{
  programs.direnv = {
    enable = true;
    enableZshIntegration = true;
    enableNushellIntegration = true;
    nix-direnv.enable = true;
    config.global.hide_env_diff = true;
  };
}
