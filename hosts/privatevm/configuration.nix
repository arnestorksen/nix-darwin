# privatevm: a private NixOS desktop in a Lima VM on the work Mac, shown in a
# window of its own (hosts/privatevm/lima.yaml). Same KDE desktop and account
# as gamix (hosts/common/desktop.nix, home/linux.nix); everything here is what
# running under Lima needs instead of real hardware.
#
# The Lima bits follow the mixos guest's baseline (~/code/mixos/modules),
# which worked them out for NixOS on this Mac, but without depending on mixos:
# this is a private machine, not a work sandbox.
{ lib, pkgs, modulesPath, ... }:

{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix") # virtio drivers, vz's as well
    ../common/desktop.nix
  ];

  networking.hostName = "privatevm";

  # dhcpcd's hostname hook would otherwise take the hostname from the DHCP
  # lease, so prompts would say "nixos". noarp skips the duplicate-address
  # probe, ~6 s per boot, pointless alone on Lima's network.
  networking.dhcpcd.extraConfig = ''
    nohook hostname
    noarp
  '';

  # --- Lima ------------------------------------------------------------------

  # Reads Lima's userdata at boot (creating the account from lima.yaml's
  # `user:`) and runs lima-guestagent. From nixos-lima's module (flake.nix).
  services.lima.enable = true;
  # Lima reaches the VM over SSH: `limactl shell`, `limactl copy`.
  services.openssh.enable = true;

  # lima-init creates the account imperatively at boot; with mutableUsers
  # false, nixos-rebuild would delete it. It also leaves the password to you:
  # `sudo passwd arne` once, for the SDDM login and the lock screen.
  users.mutableUsers = true;
  # Lima's account has no password at first, and `limactl shell` relies on
  # sudo without one.
  security.sudo.wheelNeedsPassword = false;

  # lima-init links /bin/bash at every boot, which breaks activation once
  # nixpkgs makes /bin a symlink to usr/bin. Move its link out of the way
  # first (from mixos's baseline, which explains it in full).
  system.activationScripts.limaBinBash = ''
    if [ -d /bin ] && [ ! -L /bin ] && [ -L /bin/bash ]; then
      mkdir -p -m 0755 /usr/bin
      mv -f /bin/bash /usr/bin/bash
    fi
  '';
  system.activationScripts.binsh.deps = [ "limaBinBash" ];

  # --- Boot and disk, as laid out by nixos-lima's image ------------------------

  boot.kernelParams = [ "console=tty0" ];
  boot.kernelPackages = pkgs.linuxPackages_latest;

  boot.loader.grub = {
    device = "nodev";
    efiSupport = true;
    efiInstallAsRemovable = true;
    configurationLimit = 5;
  };
  # The ESP holds only GRUB's EFI binary. At /boot (where the image mounts it)
  # GRUB would copy every generation's kernel onto the 249 MB partition and
  # fill it on a kernel bump; with /boot on the root filesystem it doesn't.
  # A fresh VM still has it at /boot: README.md's first-rebuild steps move it.
  boot.loader.efi.efiSysMountPoint = "/boot/efi";

  # Lima's virtio-blk ordering doesn't reliably match the ESP label when GRUB
  # needs it, so pin the device (as nixos-lima does).
  fileSystems."/boot/efi" = {
    device = "/dev/vda1";
    fsType = "vfat";
    options = [ "umask=0077" ];
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    autoResize = true; # grows into lima.yaml's `disk:` size
    fsType = "ext4";
    options = [ "noatime" "nodiratime" "discard" ];
  };

  # --- Desktop in a VM ---------------------------------------------------------

  # vz's virtio-gpu has no 3D acceleration for Linux guests: Mesa renders in
  # software (llvmpipe), which is fine for a desktop, not for games.
  hardware.graphics.enable = true;

  # Nothing to suspend into: the Mac does that for the whole VM.
  systemd.targets = lib.genAttrs [ "sleep" "suspend" "hibernate" "hybrid-sleep" ] (_: {
    enable = false;
  });

  nix.settings.trusted-users = [ "@wheel" ];
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.settings.auto-optimise-store = true;

  # The release nixos-lima's image was installed from. Do not change.
  system.stateVersion = "26.05";
}
