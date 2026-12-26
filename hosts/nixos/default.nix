{ lib, pkgs, user, ... }:
let
  resticBackupCtl = pkgs.callPackage ../../pkgs/restic-backup-ctl.nix { };
  liminePrimary = pkgs.callPackage ../../pkgs/limine-set-primary.nix { };
  # restic's FUSE library looks for `fusermount`, while fuse3 ships
  # `fusermount3`; expose the expected name on the mount unit's PATH.
  fusermountCompat = pkgs.runCommand "restic-fusermount-compat" { } ''
    mkdir -p $out/bin
    ln -s ${lib.getExe' pkgs.fuse3 "fusermount3"} $out/bin/fusermount
  '';
in
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/nvidia.nix
    ../../modules/nixos/limine-snapper-sync.nix
  ];

  services.limine-snapper-sync.enable = true;

  boot.kernelModules = [ "fuse" ];
  programs.fuse.userAllowOther = true;

  # Secrets (Restic credentials/password) are encrypted in secrets/nixos.yaml
  # with the host's SSH ed25519 key as the age identity.
  sops = {
    defaultSopsFile = ../../secrets/nixos.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    secrets = {
      restic_password = {
        owner = "root";
        mode = "0400";
      };
      restic_environment = {
        owner = "root";
        mode = "0400";
      };
      gcalcli_oauth = {
        sopsFile = ../../secrets/gcalcli-oauth.bin;
        format = "binary";
        owner = "anastasia";
        mode = "0400";
      };
    } // lib.optionalAttrs (builtins.pathExists ../../secrets/attic.yaml) {
      # Encrypted with the same host age key as secrets/nixos.yaml. Kept in a
      # separate file so adding it never requires re-encrypting the Restic secrets.
      attic_push_token = {
        sopsFile = ../../secrets/attic.yaml;
        owner = "anastasia";
        mode = "0400";
      };
    };
  };

  # Seed a writable copy of the gcalcli OAuth token on fresh deploys so
  # gcalcli can still rewrite it when refreshing access tokens.
  system.activationScripts.gcalcliOauth = ''
    if [ -r /run/secrets/gcalcli_oauth ] && [ ! -s /home/anastasia/.local/share/gcalcli/oauth ]; then
      install -d -o anastasia -g users -m 0700 /home/anastasia/.local/share/gcalcli
      install -o anastasia -g users -m 0600 /run/secrets/gcalcli_oauth /home/anastasia/.local/share/gcalcli/oauth
    fi
  '';

  # Btrfs storage layout (subvolumes are defined in hardware-configuration.nix).
  fileSystems = {
    "/".options = [ "compress=zstd:3" "noatime" ];
    "/home".options = [ "compress=zstd:3" "noatime" ];
    "/nix".options = [ "compress=zstd:3" "noatime" ];
    "/var/log".options = [ "compress=zstd:3" "noatime" ];
    "/.snapshots".options = [ "compress=zstd:3" "noatime" ];
  };
  services.btrfs.autoScrub.enable = true;

  # Automatic Btrfs snapshots of / (stored on the @snapshots subvolume at
  # /.snapshots): hourly timeline snapshots plus one on each boot.
  services.snapper = {
    snapshotRootOnBoot = true;
    snapshotInterval = "hourly";
    cleanupInterval = "1d";
    persistentTimer = true;
    configs.root = {
      SUBVOLUME = "/";
      FSTYPE = "btrfs";
      ALLOW_USERS = [ "anastasia" ];
      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;
      TIMELINE_LIMIT_HOURLY = 10;
      TIMELINE_LIMIT_DAILY = 7;
      TIMELINE_LIMIT_WEEKLY = 4;
      TIMELINE_LIMIT_MONTHLY = 0;
      TIMELINE_LIMIT_YEARLY = 0;
      NUMBER_CLEANUP = true;
      NUMBER_LIMIT = 10;
    };
    configs.home = {
      SUBVOLUME = "/home";
      FSTYPE = "btrfs";
      ALLOW_USERS = [ "anastasia" ];
      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;
      TIMELINE_LIMIT_HOURLY = 10;
      TIMELINE_LIMIT_DAILY = 7;
      TIMELINE_LIMIT_WEEKLY = 4;
      TIMELINE_LIMIT_MONTHLY = 0;
      TIMELINE_LIMIT_YEARLY = 0;
    };
  };

  # /home/.snapshots must be a nested Btrfs subvolume for snapper's home
  # config; create it once on activation (and replace an empty plain directory
  # if one was created before the subvolume existed).
  system.activationScripts.homeSnapshotsSubvolume = ''
    if [ -d /home ]; then
      if [ -e /home/.snapshots ] && ! ${pkgs.btrfs-progs}/bin/btrfs subvolume show /home/.snapshots >/dev/null 2>&1; then
        rmdir /home/.snapshots 2>/dev/null || true
      fi
      if [ ! -e /home/.snapshots ]; then
        ${pkgs.btrfs-progs}/bin/btrfs subvolume create /home/.snapshots || true
      fi
    fi
    if [ -d /home/.snapshots ]; then
      chown root:root /home/.snapshots 2>/dev/null || true
      chmod 750 /home/.snapshots 2>/dev/null || true
    fi
  '';

  # Restic backups to S3 (s3.brookmimir.com). Credentials come from sops-nix
  # (secrets/nixos.yaml) at /run/secrets/restic_{password,environment}.
  services.restic.backups.daily = {
    initialize = true;
    repository = "s3:https://s3.brookmimir.com/dell-xps-nixos-backups";
    passwordFile = "/run/secrets/restic_password";
    environmentFile = "/run/secrets/restic_environment";
    paths = [
      "/home/anastasia"
      "/etc"
    ];
    exclude = [
      "/home/anastasia/.cache"
      "/home/anastasia/.gvfs"
      "/home/anastasia/.local/share/Trash"
      "/home/anastasia/.local/share/nvim/lazy"
      "/home/anastasia/.local/share/Steam"
      "/home/anastasia/.local/share/flatpak"
      "/home/anastasia/.local/share/containers"
      "/home/anastasia/.cargo/registry"
      "/home/anastasia/.rustup"
      "/home/anastasia/.bun/install/cache"
      "/home/anastasia/.npm"
      "/home/anastasia/.local/share/pnpm/store"
      "/home/anastasia/.local/share/opencode/log"
      "/home/anastasia/.factorio/mods"
      "node_modules"
    ];
    timerConfig = {
      OnCalendar = "*-*-* 02:00:00";
      Persistent = true;
      RandomizedDelaySec = "15m";
    };
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 3"
    ];
    checkOpts = [ "--read-data-subset=10%" ];
    inhibitsSleep = true;
    # Emit JSON progress lines for the tray indicator.
    extraBackupArgs = [ "--json" ];
    progressFps = 0.2;
  };

  # On-demand read-only FUSE mount of snapshots for the Quickshell Time
  # Machine restore browser. Started/stopped via restic-backup-ctl (scoped
  # polkit rule below). An ACL grants the desktop user access to the parent
  # directory immediately without requiring a fresh login for the group.
  users.groups.restic-restore.members = [ user.name ];
  systemd.services.restic-mount = {
    description = "Mount Restic snapshots for restore";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ fusermountCompat ];
    environment = {
      RESTIC_REPOSITORY = "s3:https://s3.brookmimir.com/dell-xps-nixos-backups";
      RESTIC_PASSWORD_FILE = "/run/secrets/restic_password";
      RESTIC_CACHE_DIR = "/var/cache/restic-backups-daily";
    };
    serviceConfig = {
      Type = "simple";
      EnvironmentFile = "/run/secrets/restic_environment";
      Group = "restic-restore";
      ExecStartPre = [
        "${pkgs.coreutils}/bin/mkdir -p /run/restic-mount/repository"
        "${pkgs.acl}/bin/setfacl -m u:${user.name}:rx /run/restic-mount /run/restic-mount/repository"
      ];
      ExecStart = "${pkgs.restic}/bin/restic mount /run/restic-mount/repository --allow-other --no-lock";
      RuntimeDirectory = "restic-mount";
      RuntimeDirectoryMode = "0750";
    };
  };

  # Desktop notification when the scheduled Restic backup fails.
  systemd.services.restic-backup-notify = {
    description = "Notify anastasia about a failed Restic backup";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.writeShellScript "restic-backup-notify" ''
        # Stopping a backup on purpose ends it with SIGTERM; that is not a
        # failure worth an alert.
        if [ "''${MONITOR_SERVICE_RESULT:-}" = signal ] && [ "''${MONITOR_EXIT_STATUS:-}" = TERM ]; then
          exit 0
        fi
        if [ -S /run/user/1000/bus ]; then
          ${pkgs.util-linux}/bin/runuser -u anastasia -- \
            ${pkgs.coreutils}/bin/env \
            XDG_RUNTIME_DIR=/run/user/1000 \
            DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
            ${pkgs.libnotify}/bin/notify-send -u critical -a Restic \
              "Restic backup failed" \
              "Check: sudo journalctl -u restic-backups-daily.service -n 80"
        fi
      ''}";
    };
  };
  # Wait for S3 reachability before pre-start runs (NetworkManager-wait-online
  # is disabled to keep boot fast, so Persistent=true catch-up runs can fire
  # before Wi-Fi associates).
  systemd.services."restic-backups-daily" = {
    onFailure = [ "restic-backup-notify.service" ];
    serviceConfig.ExecStartPre = lib.mkBefore [
      (pkgs.writeShellScript "restic-wait-network" ''
        for _ in $(${pkgs.coreutils}/bin/seq 1 30); do
          if ${pkgs.curl}/bin/curl -fsS --max-time 3 -o /dev/null https://s3.brookmimir.com 2>/dev/null || [ "$?" -eq 22 ]; then
            exit 0
          fi
          ${pkgs.coreutils}/bin/sleep 2
        done
      '')
    ];
  };

  # Keep Limine first in the UEFI boot order after bootloader installs / switches.
  boot.loader.limine.extraInstallCommands = ''
    ${liminePrimary}/bin/limine-set-primary || true
  '';
  system.activationScripts.liminePrimary = ''
    ${liminePrimary}/bin/limine-set-primary || true
  '';

  environment.systemPackages = [ resticBackupCtl liminePrimary ];

  # Allow the backup widget to start/stop backups and mount/unmount snapshots
  # without an interactive prompt (scoped to those two units only).
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          subject.user == "anastasia" &&
          (action.lookup("unit") == "restic-backups-daily.service" ||
           action.lookup("unit") == "restic-mount.service")) {
        return polkit.Result.YES;
      }
    });
  '';

  # Run Steam on the NVIDIA dGPU by default (same env as `nvidia-offload`).
  programs.steam.package = pkgs.steam.override {
    extraEnv = {
      __NV_PRIME_RENDER_OFFLOAD = "1";
      __NV_PRIME_RENDER_OFFLOAD_PROVIDER = "NVIDIA-G0";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      __VK_LAYER_NV_optimus = "NVIDIA_only";
    };
  };

  system.stateVersion = "26.11";
}
