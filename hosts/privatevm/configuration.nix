# privatevm: a private NixOS desktop in a UTM virtual machine on the work Mac.
# Same KDE desktop and account as gamix (hosts/common/desktop.nix,
# home/linux.nix); everything here is what running in a VM needs instead of
# real hardware: vm.nix, shared with the bootstrap image create-vm.sh
# creates the VM from (bootstrap.nix). README.md has the details.
#
# UTM runs it on its QEMU backend, not Apple Virtualization: QEMU's display
# does Retina, follows the window's size, and has GPU acceleration.
{ ... }:

{
  imports = [
    ./vm.nix
    ../common/desktop.nix
  ];

  # UTM's QEMU integration: spice-vdagent shares the clipboard with the Mac
  # and resizes the desktop to the window. The guest agent is in vm.nix.
  services.spice-vdagentd.enable = true;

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
}
