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
            content = ''
              [wifi]
              url=${config.services.geoclue2.geoProviderUrl}${config.sops.placeholder.google-geolocation-key}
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

        # A failed decrypt still boots this generation, so the persist key fills the drop-in
        # After sops-install-secrets as ordering only, not a requirement and not reactivation
        # geoclue wants this, so a failure here does not stop GeoClue
        systemd.services.geoclue-google-drop-in = lib.mkIf config.services.geoclue2.enable {
          description = "Fill the GeoClue Google drop-in from the persist key";
          after = [ "sops-install-secrets.service" ];
          before = [ "geoclue.service" ];
          wantedBy = [ "geoclue.service" ];
          serviceConfig = {
            Type = "oneshot";
            User = "root";
          };
          script = ''
            set -euo pipefail
            rendered=/run/secrets/rendered/90-google.conf
            keyfile=${lib.escapeShellArg "${specialArgs.persistDir}/googleGeolocationKey"}
            url=${lib.escapeShellArg config.services.geoclue2.geoProviderUrl}

            # Leave a rendered file in place
            if [ -f "$rendered" ] && [ -s "$rendered" ]; then
              exit 0
            fi
            if [ ! -r "$keyfile" ]; then
              printf 'GeoClue Google drop-in is missing and %s is not readable\n' "$keyfile" >&2
              exit 0
            fi

            install -d -m 0751 /run/secrets /run/secrets/rendered
            umask 077
            tmp=$(mktemp /run/secrets/rendered/.90-google.conf.XXXXXX)
            trap 'rm -f "$tmp"' EXIT
            # Trailing newlines are not part of the key
            key=$(<"$keyfile")
            printf '[wifi]\nurl=%s%s\n' "$url" "$key" >"$tmp"
            chown root:geoclue "$tmp"
            chmod 0440 "$tmp"
            mv -f "$tmp" "$rendered"
          '';
        };
      }
    )
  ];
}
