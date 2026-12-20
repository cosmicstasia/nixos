{ lib, pkgs, user, ... }:
let
  jbConsoleFont = pkgs.callPackage ../../pkgs/jetbrains-mono-console-font.nix { };
in
{
  boot.loader.limine = {
    enable = true;
    maxGenerations = 10;
    # Don't allow editing kernel cmdline from the menu (init=/bin/sh).
    enableEditor = false;
    # Monochrome black/white look to match the Hexagon Plymouth splash.
    style = {
      wallpapers = [ ];
      backdrop = "000000";
      interface = {
        branding = "NixOS";
        brandingColor = "FFFFFF";
        helpColor = "888888";
        helpColorBright = "FFFFFF";
      };
      graphicalTerminal = {
        enable = true;
        foreground = "FFFFFF";
        background = "000000";
      };
    };
  };
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Animated boot splash: adi1090x "hexagon" theme (preview 34).
  boot.plymouth = {
    enable = true;
    theme = "hexagon";
    themePackages = [ pkgs.adi1090x-plymouth-themes ];
  };

  # Load the Intel KMS drivers in initrd so Plymouth runs on the DRM renderer
  # (i915 for current gen, xe for newer Intel / Framework 13 Pro).
  boot.initrd.kernelModules = [ "i915" "xe" ];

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
    polkitPolicyOwners = [ user.name ];
    customAllowedBrowsers = [ "zen" "zen-beta" ];
  };

  # Steam (enables 32-bit graphics, Steam hardware udev rules, controller support).
  # Hosts with a dGPU can override programs.steam.package in their host module.
  programs.steam.enable = true;

  # Audio.
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  # Virtual console (TTY) font: JetBrainsMono Nerd Font Mono.
  console = {
    font = "${jbConsoleFont}/share/consolefonts/JetBrainsMonoNerdFontMono.psf";
    packages = [ jbConsoleFont ];
  };

  # Input.
  services.libinput.enable = true;

  # Fingerprint auth (Goodix 27c6:63ac is supported by libfprint's goodixmoc).
  # GDM / GNOME lock screen use their own gdm-fingerprint PAM stack; restrict
  # the generic PAM integration to sudo and polkit.
  services.fprintd = {
    enable = true;
    enablePam = false;
  };
  security.pam.services.sudo.fprintAuth = true;
  security.pam.services.polkit-1.fprintAuth = true;

  # Printing.
  services.printing.enable = true;

  # Bluetooth.
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;

  # Performance / storage baselines (filesystem-specific bits live in hosts).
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
    efibootmgr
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
