{
  config,
  lib,
  specialArgs,
  ...
}:
let
  sopsAgeDir = "${specialArgs.persistDir}/sops/age";
  googleSecret = "google_geolocation_key";
in
{
  imports = [ specialArgs.inputs.sops-nix.nixosModules.sops ];

  config = lib.mkIf specialArgs.laptop {
    sops = {
      defaultSopsFile = ../secrets/google-geolocation-key.yaml;
      age = {
        keyFile = "${sopsAgeDir}/key.txt";
        generateKey = false;
        sshKeyPaths = [ ];
      };

      secrets.${googleSecret} = {
        key = "key";
        owner = "root";
        group = "geoclue";
        mode = "0440";
      };

      templates.google-geoclue-conf = {
        owner = "root";
        group = "geoclue";
        mode = "0640";
        reloadUnits = [ "geoclue.service" ];
        content = ''
          [wifi]
          url=https://www.googleapis.com/geolocation/v1/geolocate?key=${config.sops.placeholder.${googleSecret}}
        '';
      };
    };

    environment.etc."geoclue/conf.d/90-google.conf".source =
      config.sops.templates.google-geoclue-conf.path;

    # The age identity already lives on the persisted /persist volume.
    # Do not list it under environment.persistence."/persist": that would bind
    # /persist/persist/sops/age over /persist/sops/age.
  };
}