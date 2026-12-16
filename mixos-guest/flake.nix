# The mixos guest (~/code/mixos) as this machine wants it. A separate
# subflake on purpose: the guest evaluates this, and must never need the
# top-level flake's inputs -- dokken-aws-helper is git+ssh behind the
# 1Password agent, which the guest has no way to reach.
#
# Applied by `mixos apply` (installed by home/work.nix), which finds it via
# MIXOS_FLAKE, exported there too.
{
  description = "mixos guest for ars, built on mixos";

  inputs = {
    # mixos is always consumed from the local clone. This URL only serves
    # locking on the host; in the guest `mixos apply` overrides it with its copy.
    mixos.url = "git+ssh://git@github.com/tv2norge/mixos.git";
    nixpkgs.follows = "mixos/nixpkgs";

    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { nixpkgs, mixos, home-manager, ... }:
    let
      inherit (nixpkgs) lib;
      # Every .nix file in ./modules, where `mixos add` copies modules from
      # mixos's catalog. Delete a file to drop it.
      added = lib.optionals (builtins.pathExists ./modules) (
        map (name: ./modules + "/${name}") (
          lib.attrNames (
            lib.filterAttrs (name: type: type == "regular" && lib.hasSuffix ".nix" name) (
              builtins.readDir ./modules
            )
          )
        )
      );
    in
    {
      nixosConfigurations.mixos = nixpkgs.lib.nixosSystem {
        system = "aarch64-linux";
        modules = [
          mixos.nixosModules.default
          home-manager.nixosModules.home-manager
          ./guest.nix
        ] ++ added;
      };
    };
}
