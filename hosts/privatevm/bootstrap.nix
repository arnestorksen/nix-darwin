# The small system create-vm.sh starts privatevm from (privatevm-image in
# flake.nix): just enough to boot, take the setup files, and turn itself into
# the full desktop. Building the desktop into the image instead needs ~45 GB
# of scratch space on whatever builds it; this way the VM downloads it itself.
#
# Once privatevm-setup has unpacked ~/nixos-config, privatevm-install builds
# nixosConfigurations.privatevm from it and reboots into it.
{ config, pkgs, ... }:

{
  imports = [ ./vm.nix ];

  # Progress on the VM's screen rather than only in the journal: the last
  # console= is /dev/console, which services' journal+console output goes to.
  boot.kernelParams = [ "console=ttyAMA0" "console=tty1" ];

  systemd.services.privatevm-setup.onSuccess = [ "privatevm-install.service" ];

  systemd.services.privatevm-install = {
    description = "Build the privatevm desktop from ~/nixos-config and reboot into it";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = [ config.system.build.nixos-rebuild config.nix.package pkgs.git ];
    unitConfig.ConditionPathExists = "/home/arne/nixos-config/flake.nix";
    serviceConfig = {
      Type = "oneshot";
      StandardOutput = "journal+console";
      StandardError = "journal+console";
    };
    # `boot`, not `switch`: switching would stop this very service, which the
    # desktop config doesn't have. path: rather than git: the checkout belongs
    # to arne, and this runs as root.
    script = ''
      echo "privatevm: building the desktop. This downloads ~3 GB and takes a while."
      nixos-rebuild boot --flake path:/home/arne/nixos-config#privatevm
      echo "privatevm: done, rebooting into the desktop."
      systemctl reboot
    '';
  };
}
