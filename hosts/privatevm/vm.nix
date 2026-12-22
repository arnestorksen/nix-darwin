# What both privatevm configs share: the full desktop (configuration.nix) and
# the small bootstrap image create-vm.sh starts it from (bootstrap.nix).
# Boot, disk, network, and the first-boot setup that create-vm.sh feeds.
{ pkgs, ... }:

{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "privatevm";
  networking.networkmanager.enable = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  # The disk image is built without EFI variables to write to. Not needed
  # anyway: UTM's firmware boots the fallback path, EFI/BOOT/BOOTAA64.EFI,
  # which bootctl installs too.
  boot.loader.efi.canTouchEfiVariables = false;

  # Lets UTM shut the VM down cleanly, and create-vm.sh copy files in
  # (`utmctl file push`).
  services.qemuGuest.enable = true;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # The rest of the account is in hosts/common/desktop.nix; the bootstrap
  # only needs it to exist, to own ~/nixos-config.
  users.users.arne = {
    isNormalUser = true;
    extraGroups = [ "networkmanager" ];
  };

  # First-boot setup from create-vm.sh, which pushes files into
  # /var/lib/privatevm-setup through the guest agent and `ready` last:
  #   password-hash         arne's password, hashed on the Mac (mkpasswd)
  #   nixos-config.tar.gz   this repo, unpacked to ~/nixos-config
  # Each is applied once and deleted. Until then arne has no password, so
  # nobody can log in.
  systemd.tmpfiles.rules = [ "d /var/lib/privatevm-setup 0700 root root -" ];
  systemd.paths.privatevm-setup = {
    wantedBy = [ "multi-user.target" ];
    pathConfig.PathExists = "/var/lib/privatevm-setup/ready";
  };
  systemd.services.privatevm-setup = {
    description = "Apply the setup files create-vm.sh pushed in";
    path = with pkgs; [ shadow gnutar gzip coreutils ];
    serviceConfig.Type = "oneshot";
    script = ''
      dir=/var/lib/privatevm-setup
      if [ -s "$dir/password-hash" ]; then
        echo "arne:$(head -n 1 "$dir/password-hash")" | chpasswd -e
      fi
      repo=/home/arne/nixos-config
      if [ -s "$dir/nixos-config.tar.gz" ] && [ ! -e "$repo" ]; then
        mkdir "$repo"
        tar -xzf "$dir/nixos-config.tar.gz" -C "$repo" --no-same-owner
        chown -R arne:users "$repo"
      fi
      rm -f "$dir"/*
    '';
  };

  # The NixOS release this VM was first built from. Do not change.
  system.stateVersion = "26.11";
}
