# VS Code, configured entirely from Nix (settings, keybindings and MCP servers
# are read-only; change them here). Extensions missing from nixpkgs can still be
# installed by hand or by Settings Sync next to the ones below.
#
# The "Desktop" colour themes come from a tiny local extension whose theme file
# links to ~/.config/vscode-theme/desktop.json, written by `theme`. `_watch`
# makes VS Code repaint when it changes. Light/dark mode follows the system
# colour scheme, which VS Code only reads when it starts.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  desktopTheme =
    let
      id = "dotfiles.desktop-theme";
      # Themes need separate paths: VS Code derives a theme's identity from it.
      theme = label: uiTheme: path: {
        inherit label uiTheme path;
        id = label;
        _watch = true;
      };
      manifest = pkgs.writeText "package.json" (
        builtins.toJSON {
          name = "desktop-theme";
          publisher = "dotfiles";
          displayName = "Desktop Theme";
          description = "Follows the global desktop theme";
          version = "1.0.0";
          engines.vscode = "^1.74.0";
          categories = [ "Themes" ];
          contributes.themes = [
            (theme "Desktop Dark" "vs-dark" "./dark.json")
            (theme "Desktop Light" "vs" "./light.json")
          ];
        }
      );
    in
    pkgs.runCommandLocal "vscode-extension-desktop-theme-1.0.0"
      {
        passthru = {
          vscodeExtUniqueId = id;
          vscodeExtPublisher = "dotfiles";
          vscodeExtName = "desktop-theme";
        };
        version = "1.0.0";
      }
      ''
        dir=$out/share/vscode/extensions/${id}
        mkdir -p $dir
        cp ${manifest} $dir/package.json
        for mode in dark light; do
          ln -s ${config.xdg.configHome}/vscode-theme/desktop.json $dir/$mode.json
        done
      '';
  extensions = [
    desktopTheme
  ]
  ++ (with pkgs.vscode-extensions; [
    # General
    aaron-bond.better-comments
    anthropic.claude-code
    christian-kohler.path-intellisense
    donjayamanne.githistory
    eamodio.gitlens
    esbenp.prettier-vscode
    humao.rest-client
    mechatroner.rainbow-csv
    vscode-icons-team.vscode-icons

    # GitHub/GitLab, containers, remote
    github.vscode-github-actions
    github.vscode-pull-request-github
    gitlab.gitlab-workflow
    docker.docker
    hashicorp.terraform
    ms-azuretools.vscode-containers
    ms-azuretools.vscode-docker
    ms-kubernetes-tools.vscode-kubernetes-tools
    ms-vscode-remote.remote-containers
    ms-vscode-remote.remote-ssh
    ms-vscode-remote.remote-ssh-edit
    ms-vscode.remote-explorer
    tim-koehler.helm-intellisense

    # Languages
    jnoortheen.nix-ide
    mkhl.direnv
    rust-lang.rust-analyzer
    golang.go
    sumneko.lua
    ms-vscode.cpptools
    ms-vscode.cpptools-extension-pack
    ms-vscode.cmake-tools

    # Python
    ms-python.python
    ms-python.debugpy
    ms-python.vscode-python-envs
    ms-python.vscode-pylance
    astral-sh.ty
    charliermarsh.ruff
    batisteo.vscode-django
    wholroyd.jinja
    ms-toolsai.jupyter
    ms-toolsai.jupyter-keymap
    ms-toolsai.jupyter-renderers
    ms-toolsai.vscode-jupyter-cell-tags
    ms-toolsai.vscode-jupyter-slideshow

    # Web
    astro-build.astro-vscode
    bradlc.vscode-tailwindcss
    denoland.vscode-deno
    prisma.prisma
    svelte.svelte-vscode
    unifiedjs.vscode-mdx
    vue.volar

    # Java
    vscjava.vscode-java-pack
    vscjava.vscode-java-debug
    vscjava.vscode-java-dependency
    vscjava.vscode-java-test
    vscjava.vscode-maven
    vscjava.vscode-gradle
    redhat.java

    # Markup and data
    davidanson.vscode-markdownlint
    james-yu.latex-workshop
    jebbs.plantuml
    redhat.vscode-yaml
    tamasfe.even-better-toml
  ]);
in
{
  programs.vscode = {
    enable = true;
    # Hyprland isn't a desktop VS Code recognises, so name the keyring it
    # should store sign-ins in.
    argvSettings = {
      password-store = "gnome-libsecret";
      enable-crash-reporter = false;
    };

    profiles.default = {
      enableUpdateCheck = false;
      enableExtensionUpdateCheck = false;

      inherit extensions;

      userSettings = {
        # Theme engine
        "window.autoDetectColorScheme" = true;
        "workbench.preferredDarkColorTheme" = "Desktop Dark";
        "workbench.preferredLightColorTheme" = "Desktop Light";

        "window.titleBarStyle" = "custom";
        "workbench.startupEditor" = "none";
        "workbench.iconTheme" = "vscode-icons";
        "chat.disableAIFeatures" = true;
        "claudeCode.preferredLocation" = "panel";
        "editor.fontFamily" = "'JetBrainsMono Nerd Font', monospace";
        "editor.fontSize" = 13;
        "files.autoSave" = "afterDelay";
        "git.enableSmartCommit" = true;
        "git.autofetch" = true;
        "terminal.integrated.defaultProfile.linux" = "zsh";
        "terminal.integrated.shellIntegration.environmentReporting" = true;

        # Updates come from Nix.
        "extensions.autoUpdate" = false;

        "python.languageServer" = "None"; # ty instead
        "nix.enableLanguageServer" = true;
        "nix.serverPath" = lib.getExe pkgs.nixd;
        "nix.serverSettings".nixd.formatting.command = [ (lib.getExe pkgs.nixfmt) ];
      };

      keybindings = [
        {
          # Shift+Enter inserts a newline in terminal agents.
          key = "shift+enter";
          command = "workbench.action.terminal.sendSequence";
          args.text = builtins.fromJSON ''"\u001b\r"'';
          when = "terminalFocus";
        }
      ];

      userMcp = {
        servers = {
          "io.github.upstash/context7" = {
            type = "stdio";
            command = "npx";
            args = [ "@upstash/context7-mcp@1.0.31" ];
            env.CONTEXT7_API_KEY = "\${input:CONTEXT7_API_KEY}";
            gallery = "https://api.mcp.github.com";
            version = "1.0.31";
          };
          kubernetes = {
            command = "npx";
            args = [ "kubernetes-mcp-server@latest" ];
          };
        };
        # Asked for once and kept in the keyring, never in this file.
        inputs = [
          {
            id = "CONTEXT7_API_KEY";
            type = "promptString";
            description = "API key for authentication";
            password = true;
          }
        ];
      };
    };
  };

  # Marketplace copies (Settings Sync, manual installs) would shadow the Nix
  # versions, and their bundled binaries don't run on NixOS. Drop them.
  home.activation.vscodeDropShadowedExtensions =
    lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
      ''
        (
          shopt -s nullglob nocaseglob
          cd "$HOME/.vscode/extensions" 2>/dev/null || exit 0
          dropped=
          for id in ${lib.escapeShellArgs (map (e: e.vscodeExtUniqueId) extensions)}; do
            for dir in "$id"-[0-9]*; do
              [ -d "$dir" ] && [ ! -L "$dir" ] || continue
              run rm -rf -- "$dir"
              dropped=1
            done
          done
          # VS Code rebuilds this index from the directory.
          [ -z "$dropped" ] || run rm -f extensions.json .init-default-profile-extensions
        )
      '';
}
