# Port of dot_config/herdr/* (Catppuccin branch of config.toml.tmpl),
# run_onchange_after_29-herdr-plugins and run_after_28-herdr-peer-machine.
# Plugins and peers are still installed imperatively by herdr itself (it
# keeps per-machine state), but from a home-manager activation step instead
# of a chezmoi run_ script.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles;
  zsh = "${config.programs.zsh.package}/bin/zsh";
  fixShell = builtins.replaceStrings [ "/bin/zsh" ] [ zsh ];
  plugins = import ./plugins.nix;
  # Activation runs with an EMPTY PATH (home.emptyActivationPath, default
  # since stateVersion 22.11), so put the user's profile on it explicitly.
  withProfile = ''export PATH="${config.home.profileDirectory}/bin''${PATH:+:$PATH}"'';
in
{
  xdg.configFile = {
    # Colours follow the theme engine (identity under Catppuccin Mocha).
    "herdr/config.toml".text = config.lib.dotfiles.recolor (fixShell (builtins.readFile ./config.toml));
    "herdr/herdr-sesh.sh" = {
      text = config.lib.dotfiles.recolor (builtins.readFile ./herdr-sesh.sh);
      executable = true;
    };
    "herdr/plugins/config".source = ./plugins/config;
  };

  # Best-effort and offline-safe: skipped when herdr is absent; never fails
  # the activation (same contract as the chezmoi scripts).
  home.activation.herdrPlugins = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${withProfile}
    if command -v herdr >/dev/null 2>&1; then
      installed=$(herdr plugin list 2>/dev/null || true)
      ${lib.concatMapStrings (p: ''
        case "$installed" in
          *"[github:${p.repo}@"*) ;;
          *) run herdr plugin install ${lib.escapeShellArg p.repo} ${
            lib.optionalString (p ? ref) "--ref ${lib.escapeShellArg p.ref}"
          } --yes </dev/null || true ;;
        esac
      '') plugins}
    fi
  '';

  home.activation.herdrPeers = lib.mkIf (cfg.peers != [ ]) (
    lib.hm.dag.entryAfter [ "herdrPlugins" ] ''
      ${withProfile}
      if command -v herdr >/dev/null 2>&1; then
        ${lib.concatMapStrings (p: ''
          if ! herdr machine list --json 2>/dev/null | ${pkgs.jq}/bin/jq -e --arg t ${lib.escapeShellArg p.addr} 'any(.[]; .target == $t)' >/dev/null; then
            if ${pkgs.openssh}/bin/ssh -o BatchMode=yes -o ConnectTimeout=8 ${lib.escapeShellArg p.addr} true </dev/null 2>/dev/null; then
              run herdr machine add ${lib.escapeShellArg p.addr} --label ${lib.escapeShellArg p.name} --remote-session default </dev/null || true
            else
              echo "herdr: could not save ${p.name} (${p.addr}) yet; next switch retries it." >&2
            fi
          fi
        '') cfg.peers}
      fi
    ''
  );
}
