# Helix configured from Nix to mirror the Neovim/LazyVim setup:
# - same formatters, LSP servers and debuggers, exposed to hx only
#   (extraPackages) so gcc and GUI-only tools stay off the shell PATH;
# - Space-menu picker bindings, jj insert escape, C-h/j/k/l window focus;
# - colors come from the desktop theme engine (`theme` writes
#   ~/.config/helix/themes/desktop.toml; running hx reloads on SIGUSR1).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles;
  jdtls =
    if cfg.gui then
      pkgs.jdt-language-server
    else
      pkgs.jdt-language-server.override { jdk = pkgs.jdk21_headless; };
in
{
  programs.helix = {
    enable = cfg.packages.shell;
    defaultEditor = false;

    extraPackages = with pkgs; [
      fd
      ripgrep
      git
      # Nix
      nil
      nixfmt
      # Lua
      lua-language-server
      stylua
      # Python
      ty
      ruff
      # Go
      gopls
      gofumpt
      golangci-lint
      golangci-lint-langserver
      delve
      # Rust
      rust-analyzer
      rustc
      cargo
      rustfmt
      clippy
      # C/C++ (clangd/clang-format/lldb-dap)
      clang
      clang-tools
      cmake
      ninja
      lldb
      # Java
      jdtls
      # Docker, Helm, JSON/CSS/HTML, YAML, Markdown, SQL, Tailwind, TeX
      dockerfile-language-server
      docker-compose-language-service
      helm-ls
      vscode-langservers-extracted
      yaml-language-server
      marksman
      prettier
      sqlfluff
      tailwindcss-language-server
      typescript-language-server
      texlab
      # Shell
      bash-language-server
      shellcheck
      shfmt
      # Nushell LSP (`nu --lsp`)
      nushell
    ];

    settings = {
      # The desktop theme engine writes ~/.config/helix/themes/desktop.toml;
      # headless hosts (no theme command) use a built-in theme.
      theme = if cfg.gui then "desktop" else "catppuccin_mocha";

      editor = {
        # Neovim/LazyVim defaults, with options.lua's relativenumber=false.
        line-number = "absolute";
        cursorline = true;
        scrolloff = 4;
        mouse = true;
        shell = [
          "zsh"
          "-c"
        ];
        auto-completion = true;
        auto-format = true;
        editor-config = true;
        true-color = true;
        bufferline = "multiple";
        color-modes = true;
        popup-border = "all";
        end-of-line-diagnostics = "hint";

        cursor-shape = {
          normal = "block";
          insert = "bar";
          select = "underline";
        };

        soft-wrap.enable = false;

        indent-guides = {
          render = true;
          character = "│";
        };

        inline-diagnostics = {
          cursor-line = "warning";
          other-lines = "disable";
        };

        statusline = {
          left = [
            "mode"
            "spinner"
            "file-name"
            "file-modification-indicator"
          ];
          center = [ ];
          right = [
            "diagnostics"
            "selections"
            "position"
            "file-type"
            "version-control"
            "file-encoding"
          ];
          mode = {
            normal = "NORMAL";
            insert = "INSERT";
            select = "SELECT";
          };
        };

        file-picker = {
          hidden = true;
          follow-symlinks = true;
          git-ignore = true;
          git-global = true;
          git-exclude = true;
        };

        lsp = {
          display-messages = true;
          # noice.lua disables the Neovim LSP progress UI.
          display-progress-messages = false;
          display-inlay-hints = true;
          auto-signature-help = true;
          display-signature-help-docs = true;
          snippets = true;
        };
      };

      keys = {
        normal = {
          "C-s" = ":write";
          # LazyVim window navigation.
          "C-h" = "jump_view_left";
          "C-j" = "jump_view_down";
          "C-k" = "jump_view_up";
          "C-l" = "jump_view_right";
          space = {
            # Neovim's <leader><Space> find-files binding; the rest of Helix's
            # Space menu already mirrors LazyVim's pickers (f, /, s, b, d, ...).
            space = "file_picker";
            # LazyVim's <leader>- / <leader>| window splits.
            "-" = "hsplit";
            "|" = "vsplit";
          };
        };

        insert = {
          # Same insert-mode escape as Neovim's keymaps.lua.
          j = {
            j = "normal_mode";
          };
          "C-c" = "normal_mode";
        };

        select = {
          "C-s" = ":write";
          "C-h" = "jump_view_left";
          "C-j" = "jump_view_down";
          "C-k" = "jump_view_up";
          "C-l" = "jump_view_right";
        };
      };
    };

    languages = {
      language-server = {
        # Neovim's lsp.lua nil_ls settings.
        nil = {
          command = "nil";
          config = {
            nil = {
              formatting = {
                command = [ "nixfmt" ];
              };
              nix.flake = {
                autoArchive = true;
                autoEvalInputs = true;
                nixpkgsInputName = "nixpkgs";
              };
            };
          };
        };

        # Neovim's lsp.lua yamlls settings.
        yaml-language-server = {
          command = "yaml-language-server";
          args = [ "--stdio" ];
          config = {
            redhat.telemetry.enabled = false;
            yaml = {
              keyOrdering = false;
              format.enable = true;
              validate = true;
              schemaStore.enable = true;
            };
          };
        };
      };

      language = [
        {
          name = "nix";
          language-servers = [ "nil" ];
          formatter = {
            command = "nixfmt";
            args = [ "-" ];
          };
          auto-format = true;
        }
        {
          name = "python";
          language-servers = [
            "ty"
            "ruff"
          ];
          formatter = {
            command = "ruff";
            args = [
              "format"
              "--stdin-filename"
              "%{buffer_name}"
              "-"
            ];
          };
          auto-format = true;
        }
        {
          name = "bash";
          formatter = {
            command = "shfmt";
          };
          auto-format = true;
        }
        {
          name = "lua";
          formatter = {
            command = "stylua";
            args = [
              "--stdin-filepath"
              "%{buffer_name}"
              "-"
            ];
          };
          auto-format = true;
        }
        {
          name = "go";
          formatter = {
            command = "gofumpt";
          };
          auto-format = true;
        }
        {
          name = "markdown";
          language-servers = [ "marksman" ];
          formatter = {
            command = "prettier";
            args = [
              "--stdin-filepath"
              "%{buffer_name}"
            ];
          };
          auto-format = true;
        }
        {
          name = "yaml";
          language-servers = [ "yaml-language-server" ];
          auto-format = true;
        }
        {
          name = "json";
          formatter = {
            command = "prettier";
            args = [
              "--stdin-filepath"
              "%{buffer_name}"
            ];
          };
          auto-format = true;
        }
        {
          name = "jsonc";
          formatter = {
            command = "prettier";
            args = [
              "--stdin-filepath"
              "%{buffer_name}"
            ];
          };
          auto-format = true;
        }
        {
          name = "javascript";
          language-servers = [
            "typescript-language-server"
            "tailwindcss-ls"
          ];
          formatter = {
            command = "prettier";
            args = [
              "--stdin-filepath"
              "%{buffer_name}"
            ];
          };
          auto-format = true;
        }
        {
          name = "typescript";
          language-servers = [
            "typescript-language-server"
            "tailwindcss-ls"
          ];
          formatter = {
            command = "prettier";
            args = [
              "--stdin-filepath"
              "%{buffer_name}"
            ];
          };
          auto-format = true;
        }
        {
          name = "tsx";
          language-servers = [
            "typescript-language-server"
            "tailwindcss-ls"
          ];
          formatter = {
            command = "prettier";
            args = [
              "--stdin-filepath"
              "%{buffer_name}"
            ];
          };
          auto-format = true;
        }
        {
          name = "css";
          language-servers = [
            "vscode-css-language-server"
            "tailwindcss-ls"
          ];
        }
        {
          name = "html";
          language-servers = [
            "vscode-html-language-server"
            "tailwindcss-ls"
          ];
        }
        {
          name = "sql";
          formatter = {
            command = "sqlfluff";
            args = [
              "format"
              "--dialect"
              "ansi"
              "-"
            ];
          };
          auto-format = true;
        }
      ];
    };
  };
}
