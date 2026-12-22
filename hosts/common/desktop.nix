# The personal KDE desktop shared by every NixOS host: gamix, and privatevm on
# the work Mac. Hardware, gaming and anything else machine-specific stays in
# hosts/<host>/configuration.nix.
{ lib, pkgs, ... }:

{
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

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

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users."arne" = {
    isNormalUser = true;
    description = "Arne Mellesmo Størksen";
    extraGroups = [ "wheel" ];
    shell = pkgs.zsh;
  };

  # Registers zsh in /etc/shells so it's valid as a login shell above;
  # actual dotfile/config management is done by home-manager (home/common.nix).
  programs.zsh.enable = true;

  # 1Password. These modules (rather than plain home-manager packages) set up
  # the polkit rules and setuid wrapper needed for browser native-messaging
  # and system-auth unlock.
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "arne" ];
  };

  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    vivaldi
    neovim
    keepassxc # KeePass (.kdbx) password manager
  ]
  # x86_64-only in nixpkgs, so not on privatevm (aarch64).
  ++ lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
    protonmail-desktop
  ];
}
