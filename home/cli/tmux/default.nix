# Port of dot_config/tmux/tmux.conf.tmpl (the Catppuccin branch)
# + tmux.reset.conf + scripts/. TPM and the ~/.tmux/plugins/tpm external are
# gone: plugins are Nix packages, pinned by flake.lock.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs) tmuxPlugins;
  zsh = "${config.programs.zsh.package}/bin/zsh";
  # Theme engine: her Catppuccin hex codes -> the active theme (identity
  # under Catppuccin Mocha). See shared/home/options.nix.
  inherit (config.lib.dotfiles) recolor;

  # Her fork (holds the meetings script); not in nixpkgs. A generated
  # "dotfiles" flavour (the Mocha flavour, recoloured) makes it follow the
  # theme while keeping her whole status-bar layout.
  catppuccin-omerxx = tmuxPlugins.mkTmuxPlugin {
    pluginName = "catppuccin";
    version = "unstable-e30336b";
    src = pkgs.fetchFromGitHub {
      owner = "omerxx";
      repo = "catppuccin-tmux";
      rev = "e30336b79986e87b1f99e6bd9ec83cffd1da2017";
      hash = "sha256-Ig6+pB8us6YSMHwSRU3sLr9sK+L7kbx2kgxzgmpR920=";
    };
    postPatch = ''
      cp ${pkgs.writeText "catppuccin-dotfiles.tmuxtheme" (recolor ''
        thm_bg="#1e1e2e"
        thm_fg="#cdd6f4"
        thm_cyan="#89dceb"
        thm_black="#181825"
        thm_gray="#313244"
        thm_magenta="#cba6f7"
        thm_pink="#f5c2e7"
        thm_red="#f38ba8"
        thm_green="#a6e3a1"
        thm_yellow="#f9e2af"
        thm_blue="#89b4fa"
        thm_orange="#fab387"
        thm_black4="#585b70"
      '')} catppuccin-dotfiles.tmuxtheme
      # Prefer the runtime theme engine's flavour for the "dotfiles" theme.
      substituteInPlace catppuccin.tmux \
        --replace-fail 'done < "''${PLUGIN_DIR}/catppuccin-''${theme}.tmuxtheme"' \
          'done < "$(if [ "$theme" = dotfiles ] && [ -f "$HOME/.config/tmux/themes/dotfiles.tmuxtheme" ]; then echo "$HOME/.config/tmux/themes/dotfiles.tmuxtheme"; else echo "''${PLUGIN_DIR}/catppuccin-''${theme}.tmuxtheme"; fi)"'
    '';
  };
in
{
  programs.tmux = {
    enable = true;
    prefix = "C-a";
    baseIndex = 1;
    escapeTime = 0;
    historyLimit = 1000000;
    keyMode = "vi";
    mouse = true;
    terminal = "tmux-256color";
    shell = zsh;
    sensibleOnTop = false;

    plugins = [
      tmuxPlugins.sensible
      tmuxPlugins.yank
      tmuxPlugins.tmux-thumbs
      tmuxPlugins.tmux-fzf
      {
        plugin = tmuxPlugins.fzf-tmux-url;
        extraConfig = ''
          set -g @fzf-url-fzf-options '-p 60%,30% --prompt="   " --border-label=" Open URL "'
          set -g @fzf-url-history-limit '2000'
        '';
      }
      {
        plugin = catppuccin-omerxx;
        extraConfig =
          ''
              source-file ~/.config/tmux/theme.conf
              set -g @catppuccin_flavour "dotfiles"
            set -g @catppuccin_window_left_separator ""
            set -g @catppuccin_window_right_separator ""
            set -g @catppuccin_window_middle_separator " "
            set -g @catppuccin_window_number_position "left"
            set -g @catppuccin_window_default_fill "number"
            set -g @catppuccin_window_default_text "#W#{?window_activity_flag, 󰖲,}#{?window_bell_flag, 󰂞,}"
            set -g @catppuccin_window_current_fill "all"
            set -g @catppuccin_window_current_text "#W#{?window_zoomed_flag, 󰁌,}"
            set -g @catppuccin_status_modules_left "session"
            set -g @catppuccin_status_modules_right "application directory battery date_time"
            set -g @catppuccin_status_left_separator " "
            set -g @catppuccin_status_right_separator " "
            set -g @catppuccin_status_right_separator_inverse "no"
            set -g @catppuccin_status_fill "icon"
            set -g @catppuccin_status_connect_separator "no"
            set -g @catppuccin_session_icon ""
            set -g @catppuccin_application_icon "󰆍"
            set -g @catppuccin_application_text "#{pane_current_command}"
            set -g @catppuccin_directory_icon ""
            set -g @catppuccin_directory_text "#{b:pane_current_path}"
            set -g @catppuccin_battery_icon "#($HOME/.config/tmux/scripts/battery.sh icon)"
            set -g @catppuccin_battery_text "#($HOME/.config/tmux/scripts/battery.sh text)"
            set -g @catppuccin_date_time_icon "󰥔"
            set -g @catppuccin_date_time_text "%a %d %b · %H:%M"
          ''
          + lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
            set -g @catppuccin_meetings_text "#($HOME/.config/tmux/scripts/cal.sh)"
          '';
      }
      {
        plugin = tmuxPlugins.tmux-floax;
        extraConfig = ''
          set -g @floax-width '80%'
          set -g @floax-height '80%'
          set -g @floax-border-color 'magenta'
          set -g @floax-text-color 'blue'
          set -g @floax-bind 'p'
          set -g @floax-change-path 'true'
        '';
      }
      {
        plugin = tmuxPlugins.resurrect;
        extraConfig = "set -g @resurrect-strategy-nvim 'session'";
      }
      {
        plugin = tmuxPlugins.continuum;
        extraConfig = "set -g @continuum-restore 'on'";
      }
    ];

    extraConfig = ''
      source-file ~/.config/tmux/tmux.reset.conf
      set-option -as terminal-features ',xterm-ghostty:RGB:clipboard:ccolour:cstyle:extkeys:focus:hyperlinks:osc7:overline:strikethrough'
      set-option -as terminal-features ',xterm-kitty:RGB:clipboard:ccolour:cstyle:extkeys:focus:hyperlinks:osc7:overline:strikethrough'
      set -g allow-passthrough on
      set -s extended-keys on
      set -g extended-keys-format csi-u
      set -g detach-on-destroy off
      set -g renumber-windows on
      set -g set-clipboard on
      set -g status-position top
      setw -g automatic-rename on
      setw -g automatic-rename-format '#{b:pane_current_path}'
      set-environment -g SHELL '${zsh}'

      # Bindings
      bind-key n command-prompt -p "New session name: " "new-session -s '%%'"
      bind-key '$' command-prompt -I '#S' -p "Rename session: " "rename-session '%%'"
      unbind-key T
      bind-key o display-popup -E -w 80% -h 70% \
        -d "#{pane_current_path}" \
        -T " sesh " \
        -b rounded \
        ${pkgs.bash}/bin/bash "$HOME/.config/tmux/scripts/sesh-switcher.sh"
      bind - split-window -v -c "#{pane_current_path}"
      bind v split-window -h -c "#{pane_current_path}"
      bind c new-window -c "#{pane_current_path}"
      bind '"' split-window -v -c "#{pane_current_path}"
      bind % split-window -h -c "#{pane_current_path}"
      bind x kill-window
      bind q kill-pane

      # workmux: agent/worktree orchestration
      bind-key a display-popup -h 60% -w 90% -E "workmux dashboard"
      bind-key C-t run-shell "workmux sidebar"
      bind-key Tab run-shell "workmux last-agent"
      bind-key D run-shell "workmux last-done"

      # Final layout values after the theme plugin has loaded.
      set -g status-interval 5
      set -g status-left-length 40
      set -g status-right-length 120
      set -g status-justify absolute-centre
      set -g message-format '#[#{?#{command_prompt},#{E:message-command-style},#{E:message-style}}]#[align=left]#{message}'

      # Runtime theme colours (written by the theme engine).
      source-file ~/.config/tmux/theme.conf
    '';
  };

  xdg.configFile = {
    "tmux/tmux.reset.conf".source = ./tmux.reset.conf;
    "tmux/scripts/sesh-switcher.sh" = {
      source = ./scripts/sesh-switcher.sh;
      executable = true;
    };
    "tmux/scripts/cal.sh" = {
      source = ./scripts/cal.sh;
      executable = true;
    };
    "tmux/scripts/battery.sh" = {
      source = ./scripts/battery.sh;
      executable = true;
    };
  };
}
