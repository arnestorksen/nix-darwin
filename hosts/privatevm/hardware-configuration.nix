# The VM's "hardware": a UTM virtual machine on the QEMU backend (aarch64,
# UEFI, virtio disk, network and GPU). Written by hand instead of generated:
# the disk comes from the privatevm-image package in flake.nix, and these are
# the labels nixpkgs' disk-image builder gives it.
{ lib, modulesPath, ... }:

{
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  boot.initrd.availableKernelModules = [ "xhci_pci" "virtio_pci" "virtio_blk" "usbhid" "usb_storage" "sr_mod" ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
    # The image's root is only as big as the bootstrap system, on a 100 GB
    # disk (privatevm-image in flake.nix); the first boot grows the partition
    # and filesystem into the rest.
    autoResize = true;
  };
  boot.growPartition = true;

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/ESP";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
}
