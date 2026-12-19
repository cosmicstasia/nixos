# rex key bindings (dot_config/rex/init.lua), shared as-is. Prefix ctrl+a,
# same map as tmux. rex itself is not packaged in nixpkgs (see MIGRATION.md).
{ ... }:
{
  xdg.configFile."rex/init.lua".source = ./rex-init.lua;
}
