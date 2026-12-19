# Port of dot_config/private_atuin/private_config.toml (only non-default keys).
{ ... }:
{
  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
    enableNushellIntegration = true;
    flags = [ "--disable-ai" ];
    settings = {
      enter_accept = false;
      search_mode = "daemon-fuzzy";
      daemon = {
        enabled = true;
        autostart = true;
      };
      search.shells = "all";
      threads.enabled = true;
    };
  };
}
