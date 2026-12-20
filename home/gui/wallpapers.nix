# Theme wallpapers, organized under ~/Pictures/Wallpapers/themes/<name>/,
# and exposed flat in ~/.local/share/backgrounds (GNOME Settings only lists
# top-level files there).
{ lib, ... }:
let
  root = ../../wallpapers;
  files = lib.filesystem.listFilesRecursive root;
  rootPrefix = toString root + "/";
  relName =
    f:
    lib.replaceStrings [ "/" ] [ "-" ] (lib.removePrefix rootPrefix (toString f));
in
{
  home.file."Pictures/Wallpapers/themes".source = root;

  xdg.dataFile = lib.listToAttrs (
    map (f: {
      name = "backgrounds/${relName f}";
      value.source = f;
    }) files
  );
}
