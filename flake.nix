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
  };

  outputs = { self, nixpkgs, home-manager, plasma-manager, sidra, tether, ... }:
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

    # A private desktop in a UTM VM on the work Mac (README.md, privatevm).
    nixosConfigurations.privatevm = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [
        ./hosts/privatevm/configuration.nix
        (homeManager { user = ./home/linux.nix; })
      ];
    };

    # The bootable disk hosts/privatevm/create-vm.sh creates privatevm from:
    # the small bootstrap system (hosts/privatevm/bootstrap.nix), which then
    # builds the desktop above in the VM itself. Built for aarch64-linux, so
    # on the Mac it goes to the Linux builder.
    packages.aarch64-linux.privatevm-image =
      let
        inherit (nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          modules = [ ./hosts/privatevm/bootstrap.nix ];
        }) config pkgs;
        image = import "${nixpkgs}/nixos/lib/make-disk-image.nix" {
          inherit config pkgs;
          inherit (pkgs) lib;
          name = "privatevm-image";
          baseName = "privatevm";
          format = "qcow2-compressed";
          partitionTableType = "efi"; # labels: ESP and nixos
          bootSize = "1G"; # room for systemd-boot's 10 generations
          additionalSpace = "2G";
          copyChannel = false; # flakes only
          memSize = 4096;
        };
      in
      # Only as big as the bootstrap system. The disk the VM gets is 100 GB
      # (sparse: only what's written takes space); privatevm grows its root
      # into it on first boot.
      pkgs.runCommand "privatevm-qcow2" { nativeBuildInputs = [ pkgs.qemu-utils ]; } ''
        mkdir $out
        cp ${image}/privatevm.qcow2 $out/privatevm.qcow2
        chmod u+w $out/privatevm.qcow2
        qemu-img resize $out/privatevm.qcow2 100G
      '';
  };
}
