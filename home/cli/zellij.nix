# zellij was only a mise tool in chezmoi (no config tracked). Installed with
# default settings so it is available on the server as a tmux alternative.
{ ... }:
{
  programs.zellij.enable = true;
}
