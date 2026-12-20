# OpenCode desktop app + shared v2 background server as a systemd user
# service (starts with default.target; linger is enabled system-wide).
{ pkgs, ... }:
{
  home.packages = [ pkgs.opencode-desktop ];

  systemd.user.services.opencode = {
    Unit = {
      Description = "OpenCode background server";
      After = [ "network-online.target" ];
      Wants = [ "network-online.target" ];
    };
    Service = {
      Type = "simple";
      ExecStart = "${pkgs.opencode}/bin/opencode serve --service";
      Restart = "on-failure";
      RestartSec = "3";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
