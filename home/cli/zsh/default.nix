# Port of dot_zshrc + dot_zshenv.tmpl + dot_zprofile.
# zsh plugins come from nixpkgs instead of .chezmoiexternal git checkouts;
# atuin/zoxide/carapace/starship/yazi/direnv integrations come from their
# home-manager modules instead of `eval "$(tool init zsh)"`.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles;
in
{
  programs.zsh = {
    enable = true;
    dotDir = "${config.xdg.configHome}/zsh";
    enableCompletion = true;
    defaultKeymap = "emacs"; # was `bindkey -e`

    history = {
      path = "${config.home.homeDirectory}/.zsh_history";
      size = 2000;
      save = 2000;
      ignoreDups = true;
      share = true;
    };

    autosuggestion = {
      enable = true;
      strategy = [
        "history"
        "completion"
      ];
      highlight = "fg=8";
    };

    plugins = [
      {
        # Was a .chezmoiexternal git checkout; themed by fsh/palette.ini below.
        name = "fast-syntax-highlighting";
        src = "${pkgs.zsh-fast-syntax-highlighting}/share/zsh/plugins/fast-syntax-highlighting";
        file = "fast-syntax-highlighting.plugin.zsh";
      }
    ];

    shellAliases = {
      python = "python3";
      py = "python3";
      v = "nvim";
      vim = "nvim";
      vi = "nvim";
      k = "kubectl";
      lg = "lazygit";
      weather = "curl wttr.in";
      ".." = "cd ..";
      cat = "bat";
      ls = "eza --icons=auto --color=auto";
      docker = "podman";
      cd = "z";
      update = "sudo nixos-rebuild switch --flake ~/nixos#nixos";
    }
    // lib.optionalAttrs cfg.gui {
      emacs = "emacs -nw"; # emacs is desktop-only (shared/home/gui/emacs.nix)
    };

    sessionVariables = {
      KUBECONFIG = "$HOME/.kube/config";
      BUN_INSTALL = "$HOME/.bun";
    }
    // lib.optionalAttrs (cfg.talosConfig != "") { TALOSCONFIG = cfg.talosConfig; };

    initContent = lib.mkMerge [
      (lib.mkOrder 550 ''
        # Completion styles (compinit itself is run by home-manager).
        setopt AUTO_MENU COMPLETE_IN_WORD HIST_FCNTL_LOCK
      '')
      ''
        zstyle ':completion:*' menu select
        zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
        zstyle ':completion:*' squeeze-slashes true

        # In herdr's scratch popup (prefix+p), prefix then x exits the shell.
        if [[ -n ''${HERDR_SCRATCH_POPUP:-} ]]; then
          __herdr_popup_exit() { exit }
          zle -N __herdr_popup_exit
          bindkey -M emacs '^Ax' __herdr_popup_exit
        fi

        # Parse newline-delimited JSON into one JSON array, like Nushell's
        # `from ndjson`. Reads stdin or one or more files.
        from() {
          if [[ ''${1:-} != ndjson ]]; then
            print -u2 -- 'usage: from ndjson [file ...]'
            return 2
          fi
          shift
          command jq --slurp '.' -- "$@"
        }

        # Television: smart completion on Ctrl-T, history on Ctrl-X Ctrl-R.
        # Loaded before atuin's widgets win Ctrl-R / Up.
        if (( $+commands[tv] )); then
          source <(tv init zsh)
          for __keymap in emacs viins vicmd; do
            bindkey -M "$__keymap" '^T' tv-smart-autocomplete
            bindkey -M "$__keymap" '^X^R' tv-shell-history
          done
          unset __keymap
        fi

        # Worktrunk shell integration.
        if (( $+commands[wt] )); then
          eval "$(command wt config shell init zsh)"
        fi

        # Bun completions.
        [[ -s $BUN_INSTALL/_bun ]] && source "$BUN_INSTALL/_bun"

        # fast-syntax-highlighting theme: 16-colour palette so it follows the
        # terminal theme. Recompile when the ini changes.
        __fsh_ini=''${XDG_CONFIG_HOME:-$HOME/.config}/fsh/palette.ini
        if [[ -r $__fsh_ini && ( ! -e $FAST_WORK_DIR/current_theme.zsh
              || $__fsh_ini -nt $FAST_WORK_DIR/current_theme.zsh ) ]]; then
          fast-theme -q XDG:palette
        fi
        unset __fsh_ini
      ''
    ];
  };

  xdg.configFile."fsh/palette.ini".source = ./fsh-palette.ini;

  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
    enableNushellIntegration = true;
  };
  programs.carapace = {
    enable = true;
    enableZshIntegration = true;
    enableNushellIntegration = true;
  };
  programs.bat.enable = true;
  programs.eza.enable = true;
  # fzf as a plain binary: her zshrc never sourced fzf's key bindings, and
  # Atuin owns Ctrl-R (programs.fzf would also bind it).
  home.packages = [ pkgs.fzf ];
  programs.television.enable = true;

  # Server-profile bash handoff (dot_bashrc/dot_bash_profile) is not needed:
  # NixOS sets zsh as the login shell for the user declaratively.
}
