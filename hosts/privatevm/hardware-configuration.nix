# The VM's "hardware": a UTM virtual machine on the QEMU backend (aarch64,
# UEFI, virtio disk, network and GPU). Written by hand instead of generated,
# since README.md's install steps partition the disk with these labels; what
# `nixos-generate-config` writes for the same VM is equivalent and can
# replace this file.
{ lib, modulesPath, ... }:

{
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  boot.initrd.availableKernelModules = [ "xhci_pci" "virtio_pci" "virtio_blk" "usbhid" "usb_storage" "sr_mod" ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/boot";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
}
