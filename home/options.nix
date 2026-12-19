# Per-host / per-user inputs that used to be chezmoi init prompts
# (.chezmoi.toml.tmpl). Hosts set these; modules read them.
{ config, lib, ... }:
let
  inherit (lib) mkOption types;

  # base16 Catppuccin Mocha (base16-schemes' catppuccin-mocha.yaml).
  catppuccinMocha = {
    base00 = "1e1e2e";
    base01 = "313244";
    base02 = "45475a";
    base03 = "6c7086";
    base04 = "a6adc8";
    base05 = "cdd6f4";
    base06 = "f5e0dc";
    base07 = "b4befe";
    base08 = "f38ba8";
    base09 = "fab387";
    base0A = "f9e2af";
    base0B = "a6e3a1";
    base0C = "94e2d5";
    base0D = "89b4fa";
    base0E = "cba6f7";
    base0F = "f2cdcd";
  };

  # Her configs were written with Catppuccin Mocha hex codes. Each one maps
  # to the base16 role it plays, so any theme can stand in (recolor below).
  catppuccinRoles = {
    "#1e1e2e" = "base00"; # base
    "#181825" = "base00"; # mantle
    "#11111b" = "base00"; # crust
    "#313244" = "base01"; # surface0
    "#45475a" = "base02"; # surface1
    "#585b70" = "base02"; # surface2
    "#6c7086" = "base03"; # overlay0
    "#7f849c" = "base03"; # overlay1
    "#9399b2" = "base04"; # overlay2
    "#a6adc8" = "base04"; # subtext0
    "#bac2de" = "base04"; # subtext1
    "#cdd6f4" = "base05"; # text
    "#f5e0dc" = "base06"; # rosewater
    "#b4befe" = "base07"; # lavender
    "#f38ba8" = "base08"; # red
    "#eba0ac" = "base08"; # maroon
    "#fab387" = "base09"; # peach
    "#f9e2af" = "base0A"; # yellow
    "#a6e3a1" = "base0B"; # green
    "#94e2d5" = "base0C"; # teal
    "#89dceb" = "base0C"; # sky
    "#74c7ec" = "base0C"; # sapphire
    "#89b4fa" = "base0D"; # blue
    "#cba6f7" = "base0E"; # mauve
    "#f5c2e7" = "base0F"; # pink
    "#f2cdcd" = "base0F"; # flamingo
  };
in
{
  options.dotfiles = {
    profile = mkOption {
      type = types.enum [
        "server"
        "workstation"
      ];
      default = "workstation";
      description = "Was DOTFILES_PROFILE / the `profile` prompt.";
    };
    hostName = mkOption {
      type = types.str;
      description = "Machine name (peers, prompts).";
    };
    user = mkOption {
      type = types.attrs;
      description = "Identity record from shared/users (name, email, signerKeys...).";
    };
    peers = mkOption {
      type = types.listOf (
        types.submodule {
          options.name = mkOption { type = types.str; };
          options.addr = mkOption { type = types.str; };
        }
      );
      default = [ ];
      description = "Was peersSpec: other machines for ssh/herdr, over Tailscale MagicDNS.";
    };
    gitSigningKeyFile = mkOption {
      type = types.nullOr types.str;
      default = "~/.ssh/id_ed25519";
      description = "Was gitSigningKeyFile. null disables commit signing.";
    };
    obsidianVault = mkOption {
      type = types.str;
      default = "";
      description = "Was obsidianVault.";
    };
    talosConfig = mkOption {
      type = types.str;
      default = "";
      description = "Was talosConfig.";
    };
    herdrWorkspace = mkOption {
      type = types.str;
      default = "";
      description = "Was herdrWorkspace.";
    };

    # Theme engine (client/modules/themes.nix sets both from the active
    # theme). Every module that draws colours reads `colors` (or uses
    # `config.lib.dotfiles.recolor`), so switching the theme re-colours
    # everything. Servers have no theme engine and keep Catppuccin Mocha.
    theme = mkOption {
      type = types.str;
      default = "catppuccin-mocha";
      description = "Name of the active theme (client/modules/themes.nix registry).";
    };
    colors = mkOption {
      type = types.attrsOf types.str;
      default = catppuccinMocha;
      description = "Active base16 palette: base00..base0F as lowercase hex, no '#'.";
    };

    # Set to true ONLY by ./gui. The server flake asserts it stays false, so
    # a GUI closure can never reach the headless server.
    gui = mkOption {
      type = types.bool;
      default = false;
      internal = true;
    };
  };

  # recolor: rewrite the Catppuccin Mocha hex codes in a string to the active
  # palette (by role). With Catppuccin Mocha active it changes nothing, so
  # her original shades stay exact.
  config.lib.dotfiles = {
    inherit catppuccinMocha;
    recolor =
      text:
      if config.dotfiles.colors == catppuccinMocha then
        text
      else
        builtins.replaceStrings (builtins.attrNames catppuccinRoles) (map (
          role: "#${config.dotfiles.colors.${role}}"
        ) (builtins.attrValues catppuccinRoles)) text;
  };
}
