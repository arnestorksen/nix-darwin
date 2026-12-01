# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).

{ config, lib, pkgs, ... }:

{
  imports =
    [ # Include the results of the hardware scan.
      ./hardware-configuration.nix
    ];

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  # /boot is a 96M EFI partition (no room to grow it - the disk is fully
  # partitioned with a Windows dual-boot install alongside it), and each
  # generation's kernel+initrd is actually ~43M (not ~27M as first assumed),
  # plus Windows/Ubuntu bootloader files take up another ~20M. Two
  # generations (~86M) don't fit alongside those; only 1 does.
  boot.loader.systemd-boot.configurationLimit = 1;
  boot.loader.efi.canTouchEfiVariables = true;
  # Not using ZFS, but silence the eval warning about this option's
  # default (adopting the 26.11 default early since it's irrelevant here).
  boot.zfs.forceImportRoot = false;
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.settings.auto-optimise-store = true;

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # QEMU userspace emulation for aarch64, so aarch64-linux derivations
  # (e.g. Raspberry Pi 3 SD images) can be built on this x86_64 host.
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  # Games used to live on its own ext4 partition (nvme0n1p4); that partition
  # was merged into root (absorbing the old, too-small root partition) to
  # fix chronic Nix store space pressure, so /home/arne/Games is now just a
  # plain directory rather than a separate mount.

  # Swapfile for hibernation, on root (outside /home so systemd-logind's
  # ProtectHome doesn't hide it).
  # 34G covers the ~32G (30GiB) of RAM with headroom for the resume image.
  swapDevices = [
    { device = "/swapfile"; size = 34 * 1024; }
  ];

  # Hibernation resume: the kernel reads the swap header directly off the
  # block device at a byte offset (resume_offset), bypassing the filesystem,
  # since the swapfile isn't its own partition. resume_offset is computed
  # after the swapfile exists on disk (see README/commit for the command)
  # and must be recomputed if the swapfile is ever recreated or moved.
  boot.resumeDevice = "/dev/disk/by-uuid/c8a9b8f2-74f1-42b9-88b0-86853c3c6544";
  # Offset of the swapfile's first extent (in 4K blocks), from:
  #   sudo filefrag -v /swapfile | head -5
  # Must be recomputed with the same command if the swapfile is ever
  # recreated (e.g. resized) — a stale offset makes resume silently fail.
  # A plain rename/mv within the same filesystem keeps the extents, so the
  # offset is unchanged by moving the file.
  boot.kernelParams = [ "resume_offset=150892544" ];

  networking.hostName = "gamix"; # Define your hostname.
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable networking
  networking.networkmanager.enable = true;

  # Set your time zone.
  time.timeZone = "Europe/Oslo";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "nb_NO.UTF-8";
    LC_IDENTIFICATION = "nb_NO.UTF-8";
    LC_MEASUREMENT = "nb_NO.UTF-8";
    LC_MONETARY = "nb_NO.UTF-8";
    LC_NAME = "nb_NO.UTF-8";
    LC_NUMERIC = "nb_NO.UTF-8";
    LC_PAPER = "nb_NO.UTF-8";
    LC_TELEPHONE = "nb_NO.UTF-8";
    LC_TIME = "nb_NO.UTF-8";
  };

  # Enable the X11 windowing system.
  # You can disable this if you're only using the Wayland session.
  services.xserver.enable = true;

  # Enable the KDE Plasma Desktop Environment.
  services.displayManager.sddm.enable = true;
  services.desktopManager.plasma6.enable = true;
  # Unlock KWallet at login so apps using the Secret Service (Proton Pass) stay signed in.
  security.pam.services.sddm.kwallet.enable = true;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "no";
    variant = "";
  };

  # Configure console keymap
  console.keyMap = "no";

  # Enable CUPS to print documents.
  services.printing = {
    enable = true;
    # Driverless PPD generated from the printer's own IPP attributes (URF),
    # with defaults changed to A4 / plain paper / auto tray. The generic
    # "everywhere" model doesn't work: this printer lacks PWG raster.
    drivers = [
      (pkgs.runCommand "canon-mg8200-ppd" { } ''
        install -Dm644 ${./canon-mg8200.ppd} $out/share/cups/model/canon-mg8200.ppd
      '')
    ];
  };

  hardware.printers = {
    ensurePrinters = [
      {
        name = "Canon_MG8200_series";
        description = "Canon PIXMA MG8250";
        deviceUri = "ipp://D4AE49000000.local/ipp/printer";
        model = "canon-mg8200.ppd";
      }
    ];
    ensureDefaultPrinter = "Canon_MG8200_series";
  };

  # Printing/scanning for the Canon PIXMA MG8250: Canon never shipped a
  # cnijfilter driver for this model, and it's not in nixpkgs' cnijfilter2/
  # cnijfilter_4_00 either, but the printer speaks AirPrint (IPP) natively,
  # so CUPS can add it driverless over the network with no vendor driver.
  # Avahi provides the mDNS discovery driverless printing relies on.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  # Scanning: sane-pixma (bundled in sane-backends) supports the MG8200
  # series directly. openFirewall opens the ports needed for Canon's BJNP
  # network-scanner discovery protocol.
  hardware.sane = {
    enable = true;
    openFirewall = true;
  };

  # Tether: iPhone SMS/iMessage and notifications over Bluetooth (MAP/ANCS).
  # Bluetooth only: Wi-Fi features and the iOS app are not used, so the
  # firewall port stays closed. Enables BlueZ with Experimental mode and sets
  # the adapter class so the iPhone treats this machine as a hands-free device.
  programs.tether = {
    enable = true;
    bluetooth.enable = true;
  };

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    #jack.enable = true;

    # use the example session manager (no others are packaged yet so this is enabled by default,
    # no need to redefine it in your config for now)
    #media-session.enable = true;
  };

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;

  # Enable flakes
  #nix.settings.experimental-features = "nix-command flakes";

  # Rootless containers; `docker` is aliased to podman and the compat socket is provided.
  virtualisation.podman = {
    enable = true;
    dockerCompat = true;
    defaultNetwork.settings.dns_enabled = true;
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users."arne" = {
    isNormalUser = true;
    description = "Arne Mellesmo Størksen";
    extraGroups = [ "networkmanager" "wheel" ];
    shell = pkgs.zsh;
  };

  # Registers zsh in /etc/shells so it's valid as a login shell above;
  # actual dotfile/config management is done by home-manager (home/common.nix).
  programs.zsh.enable = true;

  # 32-bit support is needed for Steam/Proton; amdgpu (open-source) covers
  # both the Raphael iGPU and the RX 6800-series discrete card here.
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  # Gaming
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
  };
  programs.gamemode.enable = true;

  # GPU fan curve control (AMD RX 6800-series). Polkit rule shipped by the
  # package grants access to the "wheel" group, which arne is already in.
  programs.corectrl.enable = true;

  # NTFS "Data" disk (sda2), mounted at a fixed path on every boot. nofail so
  # a missing/unplugged drive doesn't block boot; automount defers the mount
  # until first access.
  fileSystems."/mnt/data" = {
    device = "/dev/disk/by-uuid/6A26DB4F26DB1B41";
    fsType = "ntfs3";
    options = [
      "uid=1000" "gid=100"
      "nofail"
      "x-systemd.automount"
      "x-gvfs-show" # show in Dolphin's Places panel
    ];
  };

  # Let wheel users mount internal drives (e.g. the NTFS "Data" disk) from the
  # file manager without being prompted for the login password each time.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id.indexOf("org.freedesktop.udisks2.filesystem-mount") == 0 &&
          subject.isInGroup("wheel")) {
        return polkit.Result.YES;
      }
    });
  '';

  # 1Password. These modules (rather than plain home-manager packages) set up
  # the polkit rules and setuid wrapper needed for browser native-messaging
  # and system-auth unlock.
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "arne" ];
  };

  nixpkgs.config.allowUnfree = true;

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
  #  vim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
  #  wget
    vivaldi
    protonmail-desktop
    neovim
    simple-scan # Scanning GUI for the Canon PIXMA MG8250 (via sane-pixma)
    keepassxc # KeePass (.kdbx) password manager
    # Film negative scanning: scan strip, split frames, convert to positives.
    (writers.writePython3Bin "scan-negatives"
      {
        libraries = with python3Packages; [ numpy tifffile scipy pillow ];
        doCheck = false;
      }
      (builtins.readFile ./scan-negatives.py))
    (callPackage ./cewe-photo.nix { }) # CEWE.no photo books, Windows client via Wine

    # Gaming
    lutris
    heroic # Epic Games Store + GOG, native launcher (uses legendary/gogdl)
    (callPackage ./epic-games-launcher.nix { }) # Epic's official Linux launcher
    mangohud
    protonup-qt
    discord
    prismlauncher
  ];

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  # services.openssh.enable = true;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # Minecraft "Open to LAN" discovery: the host broadcasts a multicast
  # announcement on UDP 4445 that populates the client's LAN-world list.
  networking.firewall.allowedUDPPorts = [ 4445 ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.05"; # Did you read the comment?

}
