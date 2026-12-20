# Port of dot_config/btop/btop.conf.tmpl. On desktops the client flake's
# Stylix themes btop.
{ ... }:
{
  programs.btop = {
    enable = true;
    settings = {
      vim_keys = false;
      color_theme = "current";
    };
  };
}
