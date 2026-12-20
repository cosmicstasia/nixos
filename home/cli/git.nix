# Port of private_dot_gitconfig.tmpl + dot_config/git/allowed_signers.tmpl.
# Signing uses each machine's own ~/.ssh/id_ed25519 read from disk (no
# agent, no password manager), exactly as the chezmoi setup did.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles;
  signing = cfg.gitSigningKeyFile != null;
  allowedSigners = lib.concatMapStrings (
    k:
    let
      p = lib.splitString " " k;
    in
    "${cfg.user.email} ${builtins.elemAt p 0} ${builtins.elemAt p 1}\n"
  ) cfg.user.signerKeys;
in
{
  programs.git = {
    enable = true;
    lfs.enable = true;
    settings = {
      user =
        {
          name = cfg.user.fullName;
          email = cfg.user.email;
        }
        // lib.optionalAttrs signing {
          signingkey = cfg.gitSigningKeyFile;
        };
      init.defaultBranch = "main";
    }
    // lib.optionalAttrs signing {
      gpg.format = "ssh";
      "gpg \"ssh\"".allowedSignersFile = "~/.config/git/allowed_signers";
      commit.gpgsign = true;
      tag.gpgsign = true;
    };
  };

  xdg.configFile."git/allowed_signers".text = allowedSigners;

  programs.delta.enable = true;
  programs.lazygit.enable = true;
  programs.gh.enable = true;
}
