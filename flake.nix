{
  description = "NixOS configuration (multi-host flake)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    superwhisper = {
      url = "github:superultrainc/superwhisper-linux-releases";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pods = {
      url = "github:superultrainc/pods";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Claude Code updated hourly (nixpkgs lags by days/weeks).
    # Bump with `nix flake update claude-code`.
    claude-code = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Strata file manager. Pinned to a release: it is compiled locally, so
    # following its main branch would mean a long build on every `upgrade`.
    strata = {
      url = "github:lgse/strata/v1.5.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Grok Bot desktop (official Linux builds, updated daily upstream).
    grok-bot = {
      url = "github:nickmartin1ee7/grok-bot-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      zen-browser,
      nixos-hardware,
      sops-nix,
      superwhisper,
      pods,
      claude-code,
      strata,
      grok-bot,
      ...
    }:
    let
      lib = nixpkgs.lib;
      user = import ./users/anastasia.nix;

      mkNixos =
        {
          hostName,
          system ? "x86_64-linux",
          extraModules ? [ ],
        }:
        lib.nixosSystem {
          inherit system;
          specialArgs = { inherit hostName user; };
          modules = [
            home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            ./modules/nixos/common.nix
            ./modules/nixos/workstation.nix
            ./hosts/${hostName}
            {
              # pkgs.claude-code and pkgs.strata (system + Home Manager via
              # useGlobalPkgs).
              nixpkgs.overlays = [
                claude-code.overlays.default
                (final: _prev: {
                  strata = final.callPackage "${strata}/package.nix" {
                    rarSupport = true;
                    buildCommit = strata.shortRev;
                  };
                })
              ];

              home-manager = {
                # Share the system nixpkgs + daemon build/download settings
                # so Home Manager switches don't rebuild or re-fetch deps.
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "pre-nix";
                extraSpecialArgs = {
                  inherit user;
                  zenBrowser = zen-browser.packages.${system}.default;
                  grokBot = grok-bot.packages.${system}.grok-bot;
                };
                users.${user.name} = {
                  imports = [
                    ./home/cli
                    ./home/gui
                    superwhisper.homeManagerModules.default
                    pods.homeManagerModules.default
                  ];
                  dotfiles = {
                    profile = "workstation";
                    inherit hostName user;
                    peers = [ ];
                  };
                  home.stateVersion = "26.11";
                };
              };
            }
          ]
          ++ extraModules;
        };
    in
    {
      nixosConfigurations = {
        # Current desktop (hybrid Intel + NVIDIA).
        nixos = mkNixos { hostName = "nixos"; };

        # Framework Laptop 13 Pro (Intel Core Ultra Series 3). Replace
        # hosts/framework/hardware-configuration.nix on the real machine.
        # For the AMD Ryzen AI 300 variant, use nixos-hardware module
        # `framework-amd-ai-300-series` instead.
        framework = mkNixos {
          hostName = "framework";
          extraModules = [ nixos-hardware.nixosModules.framework-intel-core-ultra-series3 ];
        };
      };

      formatter = lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (
        system: nixpkgs.legacyPackages.${system}.nixfmt-tree
      );
    };
}
