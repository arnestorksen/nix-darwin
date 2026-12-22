# privatevm: a private NixOS desktop in a UTM virtual machine on the work Mac.
# Same KDE desktop and account as gamix (hosts/common/desktop.nix,
# home/linux.nix); everything here is what running in a VM needs instead of
# real hardware. UTM's own settings for the VM are in README.md.
#
# UTM runs it on its QEMU backend, not Apple Virtualization: QEMU's display
# does Retina, follows the window's size, and has GPU acceleration.
{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../common/desktop.nix
  ];

  networking.hostName = "privatevm";
  networking.networkmanager.enable = true;
  # networkmanager: the rest of the account is in hosts/common/desktop.nix.
  users.users.arne.extraGroups = [ "networkmanager" ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  # UTM's QEMU guest integration: spice-vdagent shares the clipboard with the
  # Mac and resizes the desktop to the window; the guest agent lets UTM shut
  # the VM down cleanly.
  services.spice-vdagentd.enable = true;
  services.qemuGuest.enable = true;

  # virtio-gpu-gl: OpenGL through virgl to the Mac's GPU (UTM's "GPU
  # Supported" display), so KWin's effects and video aren't software-rendered.
  hardware.graphics.enable = true;

  # Nothing to suspend into: the Mac does that for the whole VM.
  systemd.targets = {
    sleep.enable = false;
    suspend.enable = false;
    hibernate.enable = false;
    hybrid-sleep.enable = false;
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.settings.auto-optimise-store = true;

  # The NixOS release this VM was installed from. Do not change.
  system.stateVersion = "26.11"; # install from the 26.11 ISO (README.md)
}
