# Secrets (sops-nix)

The Google Geolocation API key for GeoClue on `sandy` is stored in `secrets/google-geolocation-key.yaml` (encrypted with [sops](https://github.com/getsops/sops) and [age](https://github.com/FiloSottile/age)).

The committed file is a **placeholder**, encrypted **only** to the CI `age1pq1…` recipient in `.sops.yaml`. It is not the real Google key. Creating the laptop age identity does not let `sandy` decrypt that file. A switch fails until the laptop recipient is added and `key` is replaced with the value from `/persist/googleGeolocationKey`. Do not copy the CI private key onto the laptop, and do not commit any `AGE-SECRET-KEY` material.

## Laptop setup

On `sandy`, from a checkout of this repo:

```bash
sudo ./scripts/sops-secret.sh google-geolocation-key
```

`scripts/sops-secret.sh` is the same flow for later secrets. It creates `/persist/sops/age/key.txt` with `age-keygen -pq` when that file is missing, adds the public recipient to `.sops.yaml`, then creates or opens `secrets/<name>.yaml`. Type the secret in the sops editor. For the Google key, set `key` from `/persist/googleGeolocationKey`. Review the diff and commit it yourself. Do not commit the private key.

After that commit is deployed, rebuild and restart `geoclue.service`.

## CI

GitHub Actions secret `SOPS_AGE_KEY` is the private half of the CI recipient in `.sops.yaml`. It stays in GitHub settings only. CI does not decrypt this secret. Until the laptop recipient is on the file, a `sandy` activation that installs it will fail.
