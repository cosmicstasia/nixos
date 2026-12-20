# Override just the Zen Browser icon in Papirus-Dark: a black tile with
# off-white rings (matching Zen's official icon) instead of Papirus's light
# tile with orange rings. Installed in ~/.local/share/icons so it takes
# precedence over the Papirus package.
{ ... }:
{
  xdg.dataFile = {
    "icons/Papirus-Dark/16x16/apps/zen-browser.svg".source = ./icons/zen/16.svg;
    "icons/Papirus-Dark/22x22/apps/zen-browser.svg".source = ./icons/zen/22.svg;
    "icons/Papirus-Dark/24x24/apps/zen-browser.svg".source = ./icons/zen/24.svg;
    "icons/Papirus-Dark/32x32/apps/zen-browser.svg".source = ./icons/zen/32.svg;
    "icons/Papirus-Dark/48x48/apps/zen-browser.svg".source = ./icons/zen/48.svg;
    "icons/Papirus-Dark/64x64/apps/zen-browser.svg".source = ./icons/zen/64.svg;
  };
}
