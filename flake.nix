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
    # Hermes Agent + Desktop from the official Nix flake (compiled from
    # source, no manually hashed AppImage). Pinned to a release tag; bump it
    # with `scripts/update-tag-pins.sh`. Keep its locked nixpkgs: v1.1.0's
    # patchelf workaround does not apply to our newer nixpkgs.
    hermes-agent = {
      url = "github:NousResearch/hermes-agent/v1.1.2";
      inputs.home-manager.follows = "home-manager";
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
      hermes-agent,
      ...
    }:
    let
      lib = nixpkgs.lib;
      user = import ./users/anastasia.nix;
      # Upstream's flake leaves the package version at 0.0.0; recover the
      # release version from the locked tag so runtime/plugin checks see it.
      hermesVersion =
        let
          lock = builtins.fromJSON (builtins.readFile ./flake.lock);
          node = lock.nodes.${lock.nodes.root.inputs.hermes-agent};
        in
        lib.removePrefix "v" (node.original.ref or "0.0.0");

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
                (final: prev: {
                  # A second admin prompt replaced the first, which then never
                  # got an answer: only an empty queue was checked, not whether
                  # a prompt was already open. A warning, not an error, once
                  # upstream changes this line.
                  quickshell = prev.quickshell.overrideAttrs (old: {
                    postPatch = (old.postPatch or "") + ''
                      substituteInPlace src/services/polkit/agentimpl.cpp --replace-warn \
                        'if (this->queuedRequests.size() == 1) {' \
                        'if (!this->bActiveFlow.value()) {'
                      # Only looked for NetworkManager once, at startup, so a
                      # shell restarted while `update` had it stopped never had
                      # Wi-Fi. The backend itself waits for it to appear.
                      substituteInPlace src/network/qml.cpp --replace-warn \
                        'if (nm->isAvailable()) {' 'if (nm) {'
                    '';
                  });
                  # Packages the 2026-12-26 nixpkgs cannot build. Drop each once
                  # nixpkgs has its fix; until then they do no harm.
                  # Solaar's hid-parser asks for flit 3 but works with 4.
                  pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
                    (_: py: {
                      hid-parser = py.hid-parser.overridePythonAttrs (old: {
                        postPatch = (old.postPatch or "") + ''
                          substituteInPlace pyproject.toml \
                            --replace-warn "flit_core >=3.2,<4" "flit_core"
                        '';
                      });
                    })
                  ];
                  # PlatformIO pins an older marshmallow that does the same.
                  platformio-core = prev.platformio-core.override {
                    python3 = prev.python3 // {
                      override = args: prev.python3.override (args // {
                        packageOverrides = final.lib.composeExtensions (args.packageOverrides or (_: _: { })) (
                          _: py: {
                            marshmallow = py.marshmallow.overridePythonAttrs (old: {
                              postPatch = (old.postPatch or "") + ''
                                sed -i 's/flit_core *<4/flit_core/' pyproject.toml
                              '';
                            });
                          }
                        );
                      });
                    };
                  };
                  # Cargo 1.100 puts television's man page one folder deeper.
                  television = prev.television.overrideAttrs (old: {
                    postInstall = builtins.replaceStrings
                      [ "linux-gnu/assets/tv.1" ] [ "linux-gnu/release/assets/tv.1" ]
                      old.postInstall;
                  });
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
                  hermesAgent = hermes-agent.packages.${system}.default.override {
                    version = hermesVersion;
                  };
                };
                users.${user.name} = {
                  imports = [
                    ./home/cli
                    ./home/gui
                    superwhisper.homeManagerModules.default
                    pods.homeManagerModules.default
                    hermes-agent.homeManagerModules.default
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
