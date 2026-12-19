# "command not found" suggests the package that provides it, and `, <cmd>`
# (comma) runs anything without installing it. The nix-index database is
# built locally by a weekly timer (first run ~10 min after the first boot).
{ lib, pkgs, ... }:
{
  programs.nix-index = {
    enable = true;
    enableZshIntegration = true;
  };
  home.packages = [ pkgs.comma ];

  systemd.user = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    services.nix-index-update = {
      Unit.Description = "Update the nix-index database";
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe' pkgs.nix-index "nix-index"}";
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };
    timers.nix-index-update = {
      Unit.Description = "Weekly nix-index database update";
      Timer = {
        OnBootSec = "10min";
        OnCalendar = "weekly";
        Persistent = true;
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
