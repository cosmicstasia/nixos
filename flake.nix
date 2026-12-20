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
  };

  outputs = { self, nixpkgs, home-manager, zen-browser, nixos-hardware, ... }:
    let
      lib = nixpkgs.lib;
      user = import ./users/anastasia.nix;

      mkNixos =
        { hostName, system ? "x86_64-linux", extraModules ? [ ] }:
        lib.nixosSystem {
          inherit system;
          specialArgs = { inherit hostName user; };
          modules = [
            home-manager.nixosModules.home-manager
            # T3 Code from nixpkgs is built without the public T3 Connect
            # config. Bake in the same public identifiers official builds use
            # (not secrets) so the desktop UI and CLI can use T3 Connect.
            {
              nixpkgs.overlays = [
                (final: prev: {
                  t3code = prev.t3code.override {
                    t3code-unwrapped = prev.t3code.unwrapped.overrideAttrs (old: {
                      preBuild = ''
                        export T3CODE_CLERK_PUBLISHABLE_KEY=pk_live_Y2xlcmsudDMuY29kZXMk
                        export T3CODE_CLERK_JWT_TEMPLATE=t3-relay
                        export T3CODE_CLERK_CLI_OAUTH_CLIENT_ID=hzxSgY2cH10sDU2r
                        export T3CODE_RELAY_URL=https://relay.t3.codes
                      '' + old.preBuild;
                    });
                  };
                })
              ];
            }
            ./modules/nixos/common.nix
            ./modules/nixos/workstation.nix
            ./hosts/${hostName}
            {
              home-manager = {
                # Share the system nixpkgs + daemon build/download settings
                # so Home Manager switches don't rebuild or re-fetch deps.
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "pre-nix";
                extraSpecialArgs = {
                  inherit user;
                  zenBrowser = zen-browser.packages.${system}.default;
                };
                users.${user.name} = {
                  imports = [
                    ./home/cli
                    ./home/gui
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
