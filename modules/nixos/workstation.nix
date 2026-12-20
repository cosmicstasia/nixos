{ lib, pkgs, ... }:
{
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  networking.networkmanager.enable = true;

  # Desktop: GNOME on GDM (Wayland).
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;
  services.displayManager.defaultSession = "gnome";

  # Default terminal for GNOME apps / xdg-terminal-exec.
  xdg.terminal-exec = {
    enable = true;
    settings.default = [ "com.mitchellh.ghostty.desktop" ];
  };

  # 1Password app + CLI, with polkit unlock and Zen Browser extension support.
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "anastasia" ];
    customAllowedBrowsers = [ "zen" "zen-beta" ];
  };

  # Steam (enables 32-bit graphics, Steam hardware udev rules, controller support).
  # Run on the NVIDIA dGPU by default (same env as `nvidia-offload`).
  programs.steam = {
    enable = true;
    package = pkgs.steam.override {
      extraEnv = {
        __NV_PRIME_RENDER_OFFLOAD = "1";
        __NV_PRIME_RENDER_OFFLOAD_PROVIDER = "NVIDIA-G0";
        __GLX_VENDOR_LIBRARY_NAME = "nvidia";
        __VK_LAYER_NV_optimus = "NVIDIA_only";
      };
    };
  };

  # Audio.
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  # Input.
  services.libinput.enable = true;

  # Printing.
  services.printing.enable = true;

  # Bluetooth.
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;

  # Storage / performance.
  fileSystems = {
    "/".options = [ "compress=zstd:3" "noatime" ];
    "/home".options = [ "compress=zstd:3" "noatime" ];
    "/nix".options = [ "compress=zstd:3" "noatime" ];
    "/var/log".options = [ "compress=zstd:3" "noatime" ];
    "/.snapshots".options = [ "compress=zstd:3" "noatime" ];
  };
  services.btrfs.autoScrub.enable = true;
  services.fstrim.enable = true;
  zramSwap.enable = true;

  security.polkit.enable = true;

  programs.dconf.enable = true;

  environment.systemPackages = with pkgs; [
    neovim
    ghostty
    btop
    fastfetch
    gnome-tweaks
    dconf-editor
    opencode
    firefox
    btrfs-progs
    nushell
  ];

  environment.variables.EDITOR = "nvim";

  # Keep the store tidy on this workstation.
  programs.nh = {
    enable = true;
    clean = {
      enable = true;
      extraArgs = "--keep-since 14d --keep 5";
    };
  };
  nix.gc.automatic = lib.mkForce false;
}
