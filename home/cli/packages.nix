# Replaces dot_config/mise/config.toml (+ run_once_before_10-install-mise and
# run_onchange_after_21-mise-install). Every tool is now pinned by flake.lock
# instead of mise's "latest", and comes from cache.nixos.org prebuilt.
#
# Groups can be toggled per host. The headless server keeps all of them: it is
# meant to double as a dev box.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types optionals;
  cfg = config.dotfiles.packages;
  # A few tools exist only on nixpkgs-unstable today (herdr). The server flake
  # (stable) overlays them in from unstable; `has` keeps this module evaluable
  # either way.
  has = n: builtins.hasAttr n pkgs;
  maybe = n: optionals (has n) [ pkgs.${n} ];
  # Headless variants keep GTK/Wayland out of the server closure (caught by
  # server checks.no-gui-closure: temurin-bin pulled gtk+3, fastfetch pulled
  # wayland).
  gui = config.dotfiles.gui;
  jdk = if gui then pkgs.temurin-bin-21 else pkgs.jdk21_headless;
  fastfetch = if gui then pkgs.fastfetch else pkgs.fastfetch.minimal;
  # gradle's setup hook hard-codes the full openjdk (gtk+3), so on the
  # headless server gradle lives only in `nix develop .#java`.
  gradle = optionals gui [ pkgs.gradle ];
  # clang and gcc wrappers both ship `cc`/`c++`/`cpp`, which collide in a
  # buildEnv profile; combine them once with collision-tolerant linking.
  cppToolchain = pkgs.buildEnv {
    name = "cpp-toolchain";
    paths = [ pkgs.gcc pkgs.clang ];
    pathsToLink = [ "/bin" ];
    ignoreCollisions = true;
  };
in
{
  options.dotfiles.packages = {
    shell = mkOption {
      type = types.bool;
      default = true;
    };
    languages = mkOption {
      type = types.bool;
      default = true;
      description = "Global language runtimes (mise [tools] languages). Projects should still prefer a devShell.";
    };
    infra = mkOption {
      type = types.bool;
      default = true;
      description = "Containers, k8s, IaC.";
    };
    data = mkOption {
      type = types.bool;
      default = true;
    };
    agents = mkOption {
      type = types.bool;
      default = true;
      description = "Coding-agent CLIs.";
    };
  };

  config = {
    home.packages =
      with pkgs;
      optionals cfg.shell (
        [
          # Shell environment (atuin, bat, carapace, eza, fzf, starship, zoxide,
          # television come from their programs.* modules)
          fd
          jq
          ripgrep
          nushell
          # Terminal workspace
          tuios
          zellij
          # Agent/worktree orchestration in tmux (the tmux workmux binds).
          # Not in nixpkgs: built from shared/pkgs/workmux.nix.
          (callPackage ../../pkgs/workmux.nix { })
          sesh
          superfile
          helix
          micro
          fastfetch
          # Git and code review (gh, lazygit, delta via programs.*)
          glab
          gitleaks
          worktrunk
          git-filter-repo
          chezmoi
          # misc CLI that came from the Brewfile/pacman native set
          tree
          pv
          wget
          whois
          _7zz
          fortune
          file
          unzip
          just
          glow
          pandoc
        ]
        ++ maybe "herdr"
      )
      ++ optionals cfg.languages [
        nodejs_24
        python313
        go
        jdk
        bun
        deno
        uv
        maven
        cmake
        cppToolchain
        ruby
        # Python tooling
        ruff
        ty
        pyright
        python3Packages.ipython
        platformio
        hyfetch
        luarocks
      ]
      ++ gradle
      ++ optionals cfg.infra [
        awscli2
        kubernetes-helm
        helm-ls
        k9s
        kubectl
        opentofu
        terraform
        terraformer
        talosctl
        velero
        trivy
        butane
        ansible
        podman-tui
        dive # podman itself: NixOS virtualisation.podman / nix-darwin
      ]
      ++ optionals cfg.data [
        duckdb
        pgweb
        pgcli
        mongosh
        htmlq
        xh
        yq-go
        rclone
        yt-dlp
        postgresql_18
        valkey
      ]
      ++ optionals cfg.agents [
        claude-code
        codex
        pi-coding-agent
      ];

    # mise only runs tasks (this repo's mise.toml); it installs no tools,
    # every tool is Nix.
    programs.mise = {
      enable = true;
      enableZshIntegration = true;
    };
  };
}
