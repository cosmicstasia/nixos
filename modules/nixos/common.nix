{ lib, pkgs, hostName, user, ... }:
let
  atticPush = pkgs.callPackage ../../pkgs/attic-push.nix { };
  atticWatchStore = pkgs.callPackage ../../pkgs/attic-watch-store.nix { };
in
{
  networking.hostName = hostName;

  time.timeZone = lib.mkDefault "America/New_York";
  i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      # Hard-linking every new store path on write slows every build down.
      # Dedupe weekly in the background instead.
      auto-optimise-store = false;
      max-jobs = "auto";
      cores = 0;
      # More parallel downloads and larger transfer buffers for faster
      # substitutions on this 20-core box.
      http-connections = 50;
      max-substitution-jobs = 32;
      download-buffer-size = 67108864;
      trusted-users = [ "root" "@wheel" ];
      # mkForce so the NixOS defaults aren't appended again (avoids duplicate
      # cache entries on every lookup).
      substituters = lib.mkForce [
        "https://attic.brookmimir.com/nix-cache"
        "https://cache.nixos.org"
        "https://nix-community.cachix.org"
      ];
      trusted-public-keys = lib.mkForce [
        "nix-cache:DIECAygIp4vfjOgu2V+McoBEqn/Up6eZOAf4AsikIkg="
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
      # Don't let a sleeping/offline NAS slow down builds.
      connect-timeout = 5;
    };
    optimise = {
      automatic = true;
      dates = [ "Sun 03:45" ];
    };
  };

  # Upload new store paths to Attic in the background (waiting for the sops
  # token on hosts that have one); builds never block on uploads.
  systemd.services.attic-watch-store = {
    description = "Watch the Nix store and upload new paths to the Attic cache";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      ExecStart = "${atticWatchStore}/bin/attic-watch-store";
      Restart = "always";
      RestartSec = 10;
      RuntimeDirectory = "attic-watch-store";
      Nice = 10;
      IOSchedulingClass = "idle";
    };
  };

  nixpkgs.config.allowUnfree = true;

  # Skip building the large NixOS HTML manual / doc / info bundles on every
  # module change; man pages remain enabled.
  documentation = {
    nixos.enable = false;
    doc.enable = false;
    info.enable = false;
  };

  users.groups.tailscale = { };

  users.users.${user.name} = {
    isNormalUser = true;
    description = user.fullName;
    extraGroups = [
      "wheel"
      "networkmanager"
      "tailscale"
      "video"
      "input"
      "dialout"
    ];
    shell = pkgs.bash;
    # User systemd services (e.g. t3code) start at boot and survive logout.
    linger = true;
    openssh.authorizedKeys.keys = user.sshAuthorizedKeys;
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  networking.firewall.enable = true;

  # Default DNS: Cloudflare. NetworkManager applies these globally to every
  # connection (overriding DHCP DNS), so Tailscale's MagicDNS forwarder also
  # uses Cloudflare as its upstream resolver.
  networking.nameservers = [
    "1.1.1.1"
    "1.0.0.1"
    "2606:4700:4700::1111"
    "2606:4700:4700::1001"
  ];
  networking.networkmanager.settings = {
    global-dns = {
      resolve-mode = "backup";
    };
    "global-dns-domain-*" = {
      servers = "1.1.1.1,1.0.0.1,2606:4700:4700::1111,2606:4700:4700::1001";
    };
  };

  # Tailscale mesh VPN. The desktop user may control it from the bar widget
  # (toggle, switch exit nodes) without sudo.
  services.tailscale = {
    enable = true;
    openFirewall = true;
    extraSetFlags = [ "--operator=${user.name}" ];
  };
  # Apply the operator grant on switch-to-configuration too, not only boot.
  systemd.services.tailscaled-set.wantedBy = [ "multi-user.target" ];

  # T3 Code server, only reachable over the tailnet.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 3773 ];

  environment.systemPackages = with pkgs; [
    atticPush
    sops
    age
    ssh-to-age
    git
    vim
    curl
    wget
  ];

  system.stateVersion = lib.mkDefault "26.11";
}
