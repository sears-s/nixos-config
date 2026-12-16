{
  config,
  lib,
  pkgs,
  specialArgs,
  ...
}:
{
  # sops options exist only after this import, so other hosts must not see them
  imports = lib.optionals specialArgs.laptop [
    specialArgs.inputs.sops-nix.nixosModules.sops
    (
      { config, ... }:
      {
        # PQ identity is created by scripts/sops-secret.sh
        # generateKey would write an X25519 key instead
        sops = {
          age = {
            keyFile = "${specialArgs.persistDir}/sops/age/key.txt";
            generateKey = false;
          };

          secrets.google-geolocation-key = {
            sopsFile = ../secrets/google-geolocation-key.yaml;
            key = "key";
            # Raw key stays root-only; GeoClue reads the rendered drop-in
            mode = "0400";
            restartUnits = lib.optionals config.services.geoclue2.enable [ "geoclue.service" ];
          };

          templates."90-google.conf" = {
            # Full Google URL, so the main file can stay on the BeaconDB default
            content = ''
              [wifi]
              url=https://www.googleapis.com/geolocation/v1/geolocate?key=${config.sops.placeholder.google-geolocation-key}
            '';
            # Group-readable by geoclue, not world-readable
            mode = "0440";
            group = "geoclue";
            restartUnits = lib.optionals config.services.geoclue2.enable [ "geoclue.service" ];
          };
        };

        # Symlink to the sops render path so the key is not copied into the store
        environment.etc."geoclue/conf.d/90-google.conf".source =
          config.sops.templates."90-google.conf".path;

        # sops looks up this name when applying the template group
        users.groups.geoclue = { };

        # /persist is the real disk, not an impermanence bind of this path
        systemd.tmpfiles.rules = [
          "d ${specialArgs.persistDir}/sops 0700 root root -"
          "d ${specialArgs.persistDir}/sops/age 0700 root root -"
          "z ${specialArgs.persistDir}/sops/age/key.txt 0600 root root -"
        ];
      }
    )
  ];
}
