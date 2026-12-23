# Safe-Rust home file indexer behind the launcher's file and content search.
# Runs as a user service (persistent, thanks to linger) and keeps the index in
# ~/.local/state/dotfiles/fileindex/index.bin.
{ pkgs, ... }:
let
  fileindex = pkgs.callPackage ../../pkgs/fileindex.nix { };
in
{
  home.packages = [ fileindex ];

  systemd.user.services.fileindex = {
    Unit = {
      Description = "Home file and content indexer";
    };
    Service = {
      ExecStart = "${fileindex}/bin/fileindex serve";
      Restart = "on-failure";
      RestartSec = 2;
      Nice = 10;
      IOSchedulingClass = "idle";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
