{
  description = "NixOS configuration";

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
  };

  outputs = { self, nixpkgs, home-manager, zen-browser, ... }:
    let
      lib = nixpkgs.lib;
      user = {
        name = "anastasia";
        fullName = "Anastasia Coffman";
        email = "anastasiacoffman7@gmail.com";
        signerKeys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII7NtXra0OpPLfysYZhtvKbTrS6mUnJya1vnI5LXl7yl"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJMyohazDDiCMZxIfTuHIU4m6FQDDt4DHO86Wc1QenvX anastasia@omarchy"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDK1v4ijN1zWAgPFFAyPXVDTGjtw3ra2dRLTFGrnHKkX anastasia@macbook"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICe+R0SCMgQ6OJb6I7nhT0QspmZqsSqj1l059xPf6QLO anastasia@dell-xps"
        ];
        sshAuthorizedKeys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJMyohazDDiCMZxIfTuHIU4m6FQDDt4DHO86Wc1QenvX anastasia@omarchy"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICe+R0SCMgQ6OJb6I7nhT0QspmZqsSqj1l059xPf6QLO anastasia@dell-xps"
        ];
      };

      mkNixos =
        { hostName, system ? "x86_64-linux" }:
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
          ];
        };
    in
    {
      nixosConfigurations = {
        nixos = mkNixos { hostName = "nixos"; };
      };

      formatter = lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (
        system: nixpkgs.legacyPackages.${system}.nixfmt-tree
      );
    };
}
