# Omarchy theme wallpapers (themes/*/backgrounds from omacom/omarchy).
# Kept organized under ~/Pictures/Wallpapers/omarchy, and exposed flat in
# ~/.local/share/backgrounds (GNOME Settings only lists top-level files there).
{ lib, ... }:
let
  root = ../../wallpapers/omarchy;
  files = lib.filesystem.listFilesRecursive root;
  rootPrefix = toString root + "/";
  relName =
    f:
    lib.replaceStrings [ "/" ] [ "-" ] (lib.removePrefix rootPrefix (toString f));
in
{
  home.file."Pictures/Wallpapers/omarchy".source = root;

  xdg.dataFile = lib.listToAttrs (
    map (f: {
      name = "backgrounds/omarchy-${relName f}";
      value.source = f;
    }) files
  );
}
