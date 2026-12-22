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
  # Sync herdr plugins on demand (`herdr-sync-plugins`) rather than blocking
  # every `nixos-rebuild switch` on GitHub clones and builds.
  herdrSyncPlugins = pkgs.writeShellApplication {
    name = "herdr-sync-plugins";
    runtimeInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.curl
      pkgs.gcc
      pkgs.git
      pkgs.gnutar
      pkgs.go
      pkgs.gzip
      pkgs.jq
    ];
    text = ''
      export PATH="${config.home.profileDirectory}/bin:$PATH"
      if ! command -v herdr >/dev/null 2>&1; then
        echo "herdr is not installed" >&2
        exit 0
      fi
      installed=$(herdr plugin list 2>/dev/null || true)
      ${lib.concatMapStrings (p: ''
        case "$installed" in
          *"[github:${p.repo}@"*) ;;
          *) herdr plugin install ${lib.escapeShellArg p.repo} ${
            lib.optionalString (p ? ref) "--ref ${lib.escapeShellArg p.ref}"
          } --yes </dev/null || true ;;
        esac
      '') plugins}
    '';
  };
in
{
  home.packages = [ herdrSyncPlugins ];

  xdg.configFile = {
    # On desktops this is only a template: `theme` renders config.toml from it
    # with the active palette. Headless hosts have no theme engine.
    ${if cfg.gui then "herdr/config.base.toml" else "herdr/config.toml"}.text =
      config.lib.dotfiles.recolor (fixShell (builtins.readFile ./config.toml));
    "herdr/herdr-sesh.sh" = {
      source = ./herdr-sesh.sh;
      executable = true;
    };
    # Link individual files so ~/.config/herdr/plugins/config stays writable
    # when other plugins create their own config directories.
    "herdr/plugins/config/cloudmanic.herdr-plus/config.toml".source =
      ./plugins/config/cloudmanic.herdr-plus/config.toml;
    "herdr/plugins/config/cloudmanic.herdr-plus/projects/dev.toml".source =
      ./plugins/config/cloudmanic.herdr-plus/projects/dev.toml;
  };

  home.activation.herdrPeers = lib.mkIf (cfg.peers != [ ]) (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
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
