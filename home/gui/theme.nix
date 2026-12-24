# Runtime theme engine. `theme <name>` switches the palette for
# GNOME/GTK/Qt, Ghostty, kitty, tmux, herdr, OpenCode, Neovim, Helix, Zed,
# VS Code, Strata, btop, Starship, yazi, bat, Emacs and the wallpaper without
# a rebuild.
{ config, lib, pkgs, ... }:
let
  root = ../../themes;
  wallpapersRoot = ../../wallpapers;
  themeNames = builtins.attrNames (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir root)
  );
  isImage =
    name:
    let
      lower = lib.toLower name;
    in
    lib.hasSuffix ".png" lower
    || lib.hasSuffix ".jpg" lower
    || lib.hasSuffix ".jpeg" lower
    || lib.hasSuffix ".webp" lower;
  wallpapersFor =
    name:
    let
      dir = wallpapersRoot + "/${name}";
    in
    if builtins.pathExists dir then
      lib.sort (a: b: a < b) (
        builtins.filter isImage (
          builtins.attrNames (lib.filterAttrs (_: t: t == "regular") (builtins.readDir dir))
        )
      )
    else
      [ ];

  parseColors =
    name:
    let
      lines = lib.splitString "\n" (builtins.readFile (root + "/${name}/colors.toml"));
      parseLine =
        line:
        let
          m = builtins.match ''[[:space:]]*([a-zA-Z0-9_]+)[[:space:]]*=[[:space:]]*"?#?([0-9a-fA-F]{6})"?.*'' line;
        in
        if m == null then
          null
        else
          lib.nameValuePair (lib.toLower (builtins.elemAt m 0)) (
            "#" + lib.toLower (builtins.elemAt m 1)
          );
    in
    lib.listToAttrs (builtins.filter (x: x != null) (map parseLine lines));

  themes = lib.listToAttrs (
    map (name: {
      name = name;
      value = {
        light = builtins.pathExists (root + "/${name}/light.mode");
        colors = parseColors name;
        wallpapers = wallpapersFor name;
        btop =
          if builtins.pathExists (root + "/${name}/btop.theme") then
            builtins.readFile (root + "/${name}/btop.theme")
          else
            "";
        neovim =
          if builtins.pathExists (root + "/${name}/neovim.lua") then
            builtins.readFile (root + "/${name}/neovim.lua")
          else
            "";
      };
    }) themeNames
  );

  themesJson = pkgs.writeText "themes.json" (
    builtins.toJSON {
      default = "catppuccin";
      mini = "${pkgs.vimPlugins.mini-nvim}";
      starshipTemplate = builtins.readFile ../cli/starship.toml;
      inherit themes;
    }
  );

  theme = pkgs.writeShellApplication {
    name = "theme";
    runtimeInputs = [
      pkgs.python3
      pkgs.glib
      pkgs.procps
      pkgs.tmux
      pkgs.herdr
      pkgs.bat
      pkgs.swaybg
      pkgs.hyprland
    ];
    text = ''
      exec python3 ${./theme/theme.py} "$@"
    '';
  };
in
{
  xdg.configFile."themes/themes.json".source = themesJson;

  home.packages = [
    theme
    pkgs.adw-gtk3
  ];

  # Qt apps use the GTK3 platform theme so they follow the GNOME theme/accent.
  qt = {
    enable = true;
    platformTheme.name = "gtk3";
  };

  # Seed/refresh the runtime theme files after Home Manager writes the config
  # and dconf settings (runs after dconfSettings so it wins on color-scheme /
  # icon-theme, and then restores the user's last chosen theme).
  home.activation.themeInit = lib.hm.dag.entryAfter [ "linkGeneration" "dconfSettings" ] ''
    run ${theme}/bin/theme --init --quiet || true
  '';

  # Start the wallpaper and reload Hyprland colours once the session is up.
  systemd.user.services.theme-restore = {
    Unit = {
      Description = "Restore the saved desktop theme and wallpaper";
      PartOf = [ "hyprland-session.target" ];
      After = [ "hyprland-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${theme}/bin/theme --restore --quiet";
      # swaybg is started detached from this oneshot and must outlive it.
      KillMode = "process";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };
}
