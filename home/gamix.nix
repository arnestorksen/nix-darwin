# gamix-only home-manager settings, on top of the shared desktop in linux.nix.
{ pkgs, sidraPkg, ... }:

{
  imports = [ ./linux.nix ];

  home.packages = [
    sidraPkg # Apple Music desktop client, from the sidra flake input (not in nixpkgs)
  ];

  # Override the shared (Mac-tuned, Retina) font size for this screen.
  programs.ghostty.settings.font-size = 16;

  # Autostart CoreCtrl (GPU fan curve control) minimized to the system tray,
  # so the fan curve set there keeps applying without opening it manually.
  xdg.configFile."autostart/corectrl.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=CoreCtrl
    Exec=${pkgs.corectrl}/bin/corectrl --minimize-systray
    Icon=corectrl
    X-GNOME-Autostart-enabled=true
  '';
}
