# Neovim: her real LazyVim config (./nvim, from chezmoi dot_config/nvim) is
# kept as Lua and linked into ~/.config/nvim by home-manager. Nix provides
# the editor, every LSP/formatter/linter her LazyVim extras need, and the
# build tools lazy.nvim/treesitter expect, so Mason is disabled
# (lua/plugins/nix-mason.lua). lazy.nvim still fetches plugins, pinned by
# lazy-lock.json.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles;
  # lazy.nvim and LazyVim rewrite these two files (`:Lazy update`, `:LazyExtras`),
  # so they are seeded as writable copies instead of read-only store links.
  # `mise run nvim-sync` copies them back into the repo.
  mutable = [
    "lazy-lock.json"
    "lazyvim.json"
  ];
in
{
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
    # wl-clipboard only where there is a compositor; headless servers use
    # OSC 52 through tmux/ssh instead.
    waylandSupport = cfg.gui && pkgs.stdenv.hostPlatform.isLinux;
    withNodeJs = true;
    withPython3 = true;
    # home-manager generates ~/.config/nvim/init.lua (provider paths); her
    # init.lua (`require("config.lazy")`) is appended to it.
    initLua = builtins.readFile ./nvim/init.lua;

    extraPackages = with pkgs; [
      # toolchain lazy.nvim / treesitter / blink.cmp / image.nvim need
      git
      curl
      unzip
      gnumake
      gcc
      tree-sitter
      imagemagick
      fd
      ripgrep
      lazygit
      nodejs_24
      # formatters used by LazyVim extras (Markdown/JSON/etc)
      prettier
      markdown-toc
      # lua
      lua-language-server
      stylua
      # nix (lazyvim extra lang.nix; lsp.lua sets nil_ls mason=false)
      nil
      nixd
      nixfmt
      statix
      # python (ty is configured in lsp.lua; venv-selector uses fd; debugpy for nvim-dap)
      pyright
      ruff
      ty
      python3Packages.debugpy
      # go
      gopls
      gotools
      gofumpt
      golangci-lint
      delve
      # rust (rust-analyzer needs rustc/cargo for sysroot and Cargo projects)
      rust-analyzer
      rustc
      cargo
      rustfmt
      clippy
      # c/c++ (clangd extra); clang/clang++/cmake/ninja for building; lldb-dap
      # backs C/C++ and Rust DAP
      clang
      clang-tools
      cmake
      ninja
      lldb
      # java (java extra, nvim-jdtls)
      # headless JDK on servers keeps gtk+3 out of the closure
      (if cfg.gui then jdt-language-server else jdt-language-server.override { jdk = jdk21_headless; })
      # docker / helm / json / yaml / markdown / sql / tailwind / tex
      dockerfile-language-server
      docker-compose-language-service
      # hadolint: dropped, its Haskell deps (language-docker) don't build on
      # nixpkgs-unstable right now; use `nix run nixpkgs#hadolint` if needed.
      helm-ls
      vscode-langservers-extracted
      yaml-language-server
      marksman
      markdownlint-cli2
      sqlfluff
      tailwindcss-language-server
      texlab
      # shell
      bash-language-server
      shellcheck
      shfmt
    ] ++ lib.optional cfg.gui zathura;
  };

  # lua/ is a read-only links into the store (atomic, rollbackable).
  xdg.configFile = {
    "nvim/lua".source = ./nvim/lua;
    "nvim/stylua.toml".source = ./nvim/stylua.toml;
  };

  home.activation.nvimMutableFiles = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    lib.concatMapStrings (f: ''
      if [ ! -e "${config.xdg.configHome}/nvim/${f}" ] || [ -L "${config.xdg.configHome}/nvim/${f}" ]; then
        run rm -f "${config.xdg.configHome}/nvim/${f}"
        run install -Dm644 ${./nvim + "/${f}"} "${config.xdg.configHome}/nvim/${f}"
      fi
    '') mutable
  );

  # Theme engine: ~/.config/nvim/dotfiles-theme.lua is written at runtime by
  # the theme script (read by lua/plugins/colorscheme.lua).

  home.sessionVariables = lib.optionalAttrs (cfg.obsidianVault != "") {
    OBSIDIAN_VAULT = cfg.obsidianVault; # read by lua/plugins/obsidian.lua
  } // {
    # Use the Nix-packaged plugin (node-based) instead of letting
    # markdown-preview.nvim download a generic Linux ELF that NixOS can't run.
    NEOVIM_MARKDOWN_PREVIEW_DIR = "${pkgs.vimPlugins.markdown-preview-nvim}";
  };
}
