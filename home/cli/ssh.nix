# Port of private_dot_ssh/modify_private_config.
# chezmoi merged a managed block into an otherwise hand-edited ~/.ssh/config.
# home-manager owns the whole file instead, and `Include`s
# ~/.ssh/config.local, so hand-written hosts move there once at cutover and
# keep working. (authorized_keys moved to NixOS: users.users.<n>.openssh.)
{ config, lib, ... }:
let
  cfg = config.dotfiles;
  ownKey = {
    IdentitiesOnly = "yes";
    IdentityFile = "~/.ssh/id_ed25519";
    IdentityAgent = "none";
  };
  gitHosts = {
    "ssh.git.brookmimir.com" = ownKey // {
      Port = 2222;
      User = "git";
    }; # BrookMimir work git (not where dotfiles-nix lives)
    "github.com" = ownKey // {
      User = "git";
    };
  };
  tailnetHosts = {
    # Remote workstation over Tailscale; shows up in T3 Code's SSH host picker.
    arch = ownKey // {
      User = "anastasia";
      HostName = "100.83.168.60";
    };
  };
  peerHosts = lib.listToAttrs (
    map (p: {
      name = "${p.name} ${p.addr}";
      value = ownKey // {
        HostName = p.addr;
      };
    }) cfg.peers
  );
in
{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    includes = [ "~/.ssh/config.local" ];
    settings = peerHosts // gitHosts // tailnetHosts;
  };
}
