# Emacs: her config (chezmoi dot_config/emacs) linked as files. Emacs and its
# packages stay managed by her init.el (package.el/elpa at runtime); Nix
# provides the binary + vterm/treesitter build deps. Desktop-only, as in the
# chezmoi server profile (.chezmoiignore dropped emacs on servers).
{
  config,
  lib,
  pkgs,
  ...
}:
{
  programs.emacs = {
    enable = true;
    package = if pkgs.stdenv.hostPlatform.isDarwin then pkgs.emacs else pkgs.emacs-pgtk;
    extraPackages = epkgs: [
      epkgs.vterm
      epkgs.treesit-grammars.with-all-grammars
    ];
  };

  xdg.configFile = {
    "emacs/init.el".source = ./emacs-config/init.el;
    "emacs/lisp".source = ./emacs-config/lisp;
    "emacs/themes".source = ./emacs-config/themes;
    "emacs/change-emacs-theme.sh" = {
      source = ./emacs-config/change-emacs-theme.sh;
      executable = true;
    };
  };

  # Emacs writes custom.el and current-theme itself: seed writable copies.
  home.activation.emacsMutable = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for f in custom.el current-theme; do
      if [ ! -e "${config.xdg.configHome}/emacs/$f" ]; then
        run install -Dm644 ${./emacs-config}/$f "${config.xdg.configHome}/emacs/$f"
      fi
    done
  '';
}
