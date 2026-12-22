{
  description = "My NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    sidra.url = "github:wimpysworld/sidra";

    tether = {
      url = "github:zackb/tether";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # privatevm only: services.lima, which reads Lima's userdata at boot,
    # creates the account and runs lima-guestagent.
    nixos-lima = {
      url = "github:nixos-lima/nixos-lima";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, plasma-manager, sidra, tether, nixos-lima, ... }:
  let
    # home-manager for a host: the shared settings plus the user's own module.
    homeManager = { user, extraSpecialArgs ? { } }: {
      imports = [ home-manager.nixosModules.home-manager ];
      home-manager.useGlobalPkgs = true;
      home-manager.sharedModules = [ plasma-manager.homeModules.plasma-manager ];
      home-manager.extraSpecialArgs = extraSpecialArgs;
      home-manager.users.arne = import user;
    };
  in
  {
    nixosConfigurations.gamix = nixpkgs.lib.nixosSystem rec {
      system = "x86_64-linux";
      modules = [
        ./hosts/gamix/configuration.nix
        tether.nixosModules.default
        (homeManager {
          user = ./home/gamix.nix;
          extraSpecialArgs.sidraPkg = sidra.packages.${system}.default;
        })
      ];
    };

    # A private desktop in a Lima VM on the work Mac: hosts/privatevm/lima.yaml.
    nixosConfigurations.privatevm = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [
        ./hosts/privatevm/configuration.nix
        nixos-lima.nixosModules.lima
        (homeManager { user = ./home/linux.nix; })
      ];
    };
  };
}
