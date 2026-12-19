{
  description = "NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs, ... }:
    let
      lib = nixpkgs.lib;
      mkNixos =
        { hostName, system ? "x86_64-linux" }:
        lib.nixosSystem {
          inherit system;
          specialArgs = { inherit hostName; };
          modules = [
            ./modules/nixos/common.nix
            ./modules/nixos/workstation.nix
            ./hosts/${hostName}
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
