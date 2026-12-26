# A separate "NixOS EAC" boot entry for Easy Anti-Cheat Linux v2 games.
#
# EAC v2 only trusts a boot in which every step is signed by a known vendor, so
# a kernel signed with this machine's own key does not count. This entry runs
# the same NixOS configuration on CachyOS's signed kernel:
#
#   firmware -> systemd-boot (signed by CachyOS) -> kernel (signed by CachyOS)
#
# Limine is not part of that chain. Its menu entry only tells the firmware to
# start the other one on the next boot; the boot after that is normal again.
{ config, extendModules, lib, pkgs, ... }:
let
  cfg = config.boot.eac;
  packages = cfg.packages;
  nvidia = config.hardware.nvidia.enabled;
  label = "NixOS EAC";
  esp = config.boot.loader.efi.efiSysMountPoint;

  # The same system again, on the signed kernel.
  eacSystem = extendModules {
    modules = [
      {
        boot.eac.active = true;
        boot.kernelPackages = lib.mkForce packages.linuxPackages;
        # The kernel refuses modules CachyOS did not sign.
        boot.extraModulePackages = lib.mkForce (lib.optional nvidia packages.nvidiaModules);
        boot.kernelParams = lib.mkOverride 0 (
          lib.filter (
            param:
            !lib.elem (lib.head (lib.splitString "=" param)) [
              "lockdown"
              "lsm"
              "iommu"
              "iommu.passthrough"
              "intel_iommu"
              "module.sig_enforce"
              "sysctl.kernel.kexec_load_disabled"
            ]
          ) config.boot.kernelParams
          # What the game checks for, as in CachyOS's own setup.
          ++ [
            "lockdown=integrity"
            "lsm=landlock,lockdown,yama,integrity,bpf"
            "intel_iommu=on"
            "iommu.passthrough=0"
            "module.sig_enforce=1"
            "sysctl.kernel.kexec_load_disabled=1"
          ]
        );
      }
      (lib.mkIf nvidia {
        # NVIDIA's libraries must be the exact version of the signed modules.
        hardware.nvidia = {
          package = lib.mkForce (
            if config.hardware.nvidia.package.version == packages.nvidiaPins.version then
              config.hardware.nvidia.package
            else
              config.boot.kernelPackages.nvidiaPackages.mkDriver {
                inherit (packages.nvidiaPins) version;
                sha256_64bit = packages.nvidiaPins.sha256;
                # Marks the driver as having open modules; never built here.
                openSha256 = lib.fakeHash;
                useSettings = false;
                usePersistenced = false;
              }
          );
          nvidiaSettings = lib.mkForce false;
        };
      })
    ];
  };
  eac = eacSystem.config;

  loaderConf = pkgs.writeText "loader.conf" ''
    default nixos-eac.conf
    timeout 0
    editor no
  '';
  entryConf = pkgs.writeText "nixos-eac.conf" ''
    title ${label}
    linux /limine/eac/vmlinuz.efi
    initrd /limine/eac/initrd
    options init=${eac.system.build.toplevel}/init ${toString eac.boot.kernelParams}
  '';
  # Limine's installer clears unknown files under limine/ first, so the large
  # ones also disappear by themselves when this module is disabled. The kernel
  # comes straight from its package: NixOS may rebuild the image it boots, which
  # would lose the signature.
  installFiles = pkgs.writeShellScript "install-eac-files" ''
    set -euo pipefail
    PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.diffutils ]}
    put() {
      cmp -s "$1" "${esp}/$2" && return
      mkdir -p "$(dirname "${esp}/$2")"
      cp "$1" "${esp}/$2.tmp"
      mv "${esp}/$2.tmp" "${esp}/$2"
    }
    put ${packages.kernel}/bzImage limine/eac/vmlinuz.efi
    put ${eac.system.build.toplevel}/initrd limine/eac/initrd
    put ${packages.systemdBoot}/systemd-bootx64.efi efi/nixos-eac/systemd-bootx64.efi
    put ${loaderConf} loader/loader.conf
    put ${entryConf} loader/entries/nixos-eac.conf
    sync -f ${esp}
  '';

  command = pkgs.callPackage ../../pkgs/eac/command.nix {
    inherit label esp;
    caName = "CachyOS EAC CA";
  };
in
{
  options.boot.eac = {
    enable = lib.mkEnableOption "a boot entry for Easy Anti-Cheat Linux v2 games";
    active = lib.mkOption {
      type = lib.types.bool;
      default = false;
      internal = true;
      description = "Whether this is the EAC entry's own configuration.";
    };
    packages = lib.mkOption {
      type = lib.types.raw;
      default = pkgs.callPackage ../../pkgs/eac { };
      internal = true;
      description = "The signed boot files and the EAC service.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      environment.systemPackages = [
        command
        pkgs.heroic
      ];

      # Switching would put the normal system's libraries on the other kernel.
      system.preSwitchChecks.eac = lib.mkIf (!cfg.active) ''
        case "''${2-}" in
          switch|test)
            if [[ "$(${pkgs.coreutils}/bin/uname -r)" == *-cachyos-eac ]]; then
              echo "This is the EAC boot entry. Restart into the normal one, then update." >&2
              exit 1
            fi
            ;;
        esac
      '';
    })

    (lib.mkIf (cfg.enable && !cfg.active) {
      assertions = [
        {
          assertion = config.boot.loader.limine.enable && config.boot.loader.limine.secureBoot.enable;
          message = "boot.eac needs Limine with Secure Boot signing.";
        }
        {
          assertion = eac.boot.initrd.secrets == { };
          message = "boot.eac cannot use boot.initrd.secrets.";
        }
        {
          assertion = nvidia -> config.hardware.nvidia.open == true;
          message = "boot.eac only has signed modules for NVIDIA's open driver.";
        }
      ];

      boot.loader.limine = {
        extraEntries = ''
          /${label}
          comment: Restart once into the entry for Easy Anti-Cheat games
          protocol: efi_boot_entry
          entry: ${label}
        '';
        # Copied here rather than through additionalFiles: an assertion in
        # nixpkgs evaluates every entry of that, which would make even a plain
        # `nix flake check` evaluate this whole second system.
        extraInstallCommands = ''
          { ${installFiles} && ${lib.getExe command} install; } || echo "warning: could not update the ${label} boot entry" >&2
        '';
      };
    })

    (lib.mkIf (cfg.enable && cfg.active) {
      # Epic's anti-cheat service. A game starts it through the socket. Unit
      # settings follow the ones inside the program itself.
      systemd.sockets.easyanticheat_eos = {
        description = "Easy Anti-Cheat (Epic Online Services) socket";
        wantedBy = [ "sockets.target" ];
        socketConfig.ListenSequentialPacket = "@easyanticheat_eos";
      };
      systemd.services.easyanticheat_eos = {
        description = "Easy Anti-Cheat (Epic Online Services)";
        requires = [ "easyanticheat_eos.socket" ];
        startLimitIntervalSec = 10;
        startLimitBurst = 20;
        environment = {
          EAC_MODE_SERVICE = "1";
          LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.systemd pkgs.libgcc ];
        };
        # It only serves users that have a file named after their uid.
        preStart = ''
          dir=/var/lib/easyanticheat_eos/authorizedusers
          rm -rf "$dir"
          mkdir -p "$dir"
          for user in ${lib.escapeShellArgs (lib.attrNames (lib.filterAttrs (_: u: u.isNormalUser) config.users.users))}; do
            if uid="$(id -u "$user")"; then touch "$dir/$uid"; fi
          done
        '';
        serviceConfig = {
          ExecStart = lib.getExe packages.service;
          BindReadOnlyPaths = [ "${pkgs.stdenv.cc.bintools.dynamicLinker}:/lib64/ld-linux-x86-64.so.2" ];
          Type = "notify";
          NotifyAccess = "main";
          NonBlocking = true;
          TimeoutStartSec = 10;
        };
      };
    })
  ];
}
