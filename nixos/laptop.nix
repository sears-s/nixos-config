{
  config,
  lib,
  pkgs,
  specialArgs,
  ...
}:
lib.mkIf specialArgs.laptop {
  # Add NTFS support
  boot.supportedFilesystems = [ "ntfs" ];

  # Enable Bluetooth
  hardware.bluetooth.enable = true;

  # Enable NetworkManager and WiFi
  networking.networkmanager = {
    enable = true;
    wifi.powersave = true;
  };

  services = {
    # Automatic timezone
    automatic-timezoned.enable = true;

    # Needed for casting
    avahi.enable = true;

    # Bluetooth manager
    blueman.enable = config.hardware.bluetooth.enable;

    # Google Wi-Fi geolocation. The URL stays in this file. sops substitutes only the key.
    geoclue2.enable = true;

    # Thunderbolt daemon
    hardware.bolt.enable = true;

    # Enable sound
    pipewire = {
      enable = true;
      pulse.enable = true;
    };

    # Enable printing
    printing.enable = true;

    # Enable power management
    # TODO: replace with tuneD when available for Nix
    tlp.enable = true;

    # Automatically mount removable media to /run/media
    udisks2.enable = true;
  };

  # Drop-in overrides the BeaconDB default. Only the key is a sops placeholder.
  sops.templates.google-geoclue-conf.content = ''
    [wifi]
    url=https://www.googleapis.com/geolocation/v1/geolocate?key=${config.sops.placeholder.google_geolocation_key}
  '';

  # Disable reboots after automatic updates
  system.autoUpgrade.allowReboot = lib.mkForce false;

  # Keep SSH installed but disable the service
  systemd.services.sshd = {
    wantedBy = lib.mkForce [ ];
    stopIfChanged = lib.mkForce true;
  };
}
