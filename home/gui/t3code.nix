# T3 Code background server as a systemd user service. Runs the nixpkgs
# package's `t3 serve` (no browser); lingering is enabled system-wide so it
# starts at boot. Update it through Nix instead of `t3 update`/`t3 service
# install`.
#
# It uses its own T3 home (~/.t3-service) so the desktop app, which owns
# ~/.t3 and starts its own local server, doesn't hit the home-ownership lock.
{ config, pkgs, ... }:
{
  systemd.user.services.t3code = {
    Unit = {
      Description = "T3 Code server";
      StartLimitIntervalSec = "300";
      StartLimitBurst = 5;
    };
    Service = {
      Type = "simple";
      WorkingDirectory = config.home.homeDirectory;
      Environment = [
        "T3CODE_HOME=${config.home.homeDirectory}/.t3-service"
        # Listen on all interfaces (0.0.0.0:3773); the firewall allows port
        # 3773 only on tailscale0. Pair with `t3 pair --base-dir ~/.t3-service`.
        "T3CODE_LAN=true"
      ];
      ExecStart = "${pkgs.t3code}/bin/t3 serve";
      Restart = "always";
      RestartSec = "5";
      KillMode = "mixed";
      OOMPolicy = "continue";
      CPUWeight = 1000;
      MemoryLow = "1536M";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
