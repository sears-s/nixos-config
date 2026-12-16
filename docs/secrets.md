# Secrets (sops-nix)

The Google Geolocation API key for GeoClue on `sandy` is stored in `secrets/google-geolocation-key.yaml` (encrypted with [sops](https://github.com/getsops/sops) and [age](https://github.com/FiloSottile/age)).

The committed file is a **placeholder**, encrypted **only** to the CI `age1pq1…` recipient in `.sops.yaml`. It is not the real Google key. Creating `/persist/sops/age/key.txt` alone does not let `sandy` decrypt it. A `nixos-rebuild switch` on the laptop fails until you add your own age recipient, re-encrypt, and replace `key` with the value from `/persist/googleGeolocationKey`. Do not copy the CI private key onto the laptop, and do not commit any `AGE-SECRET-KEY` material.

## Laptop setup (Sears)

Run once on `sandy` (as root). Uses post-quantum age (`age-keygen -pq`, ML-KEM-768 + X25519 hybrid).

```bash
sudo mkdir -p /persist/sops/age
sudo chmod 700 /persist/sops/age

# Generate identity on persistent storage (do not commit)
sudo age-keygen -pq -o /persist/sops/age/key.txt
sudo chmod 600 /persist/sops/age/key.txt
sudo age-keygen -y /persist/sops/age/key.txt | sudo tee /persist/sops/age/key.pub
```

Add the printed `age1pq1…` recipient to `.sops.yaml` under `creation_rules`, then from your `nixos-config` clone:

```bash
cd ~/proj/nixos-config
export SOPS_AGE_KEY_FILE=/persist/sops/age/key.txt
sops updatekeys -y secrets/google-geolocation-key.yaml
sops secrets/google-geolocation-key.yaml   # set `key` to your real Google API key, save
git add .sops.yaml secrets/google-geolocation-key.yaml
git commit -m "Rekey Google geolocation secret for sandy"
```

Rebuild and reboot (or restart `geoclue.service`) so the Wi-Fi URL drop-in is installed.

## Post-merge checklist (sandy)

Merging this PR does **not** by itself enable Google geolocation on the laptop until you complete:

- [ ] PQ age identity at `/persist/sops/age/key.txt`
- [ ] Laptop `age1pq1…` recipient added to `.sops.yaml` and `sops updatekeys`
- [ ] Real Google API key written into `secrets/google-geolocation-key.yaml`
- [ ] `nixos-rebuild switch` on `sandy` and `systemctl restart geoclue.service`
- [ ] GitHub repo secret `SOPS_AGE_KEY` set (CI only; optional for local builds)

## Grok apps (not sops)

- **Grok Bot** (desktop): `~/.config/Grok Bot`
- **Grok Build** (CLI `grok` / `agent`): `~/.grok` (`$GROK_HOME`, includes `auth.json` and `config.toml`)

Both paths are persisted on `sandy` via impermanence.

## CI

GitHub Actions secret `SOPS_AGE_KEY` must be the private half of the CI recipient in `.sops.yaml`. That identity stays in GitHub settings only. The encrypted file holds a placeholder so evaluation succeeds; CI boots the `test` host and does not decrypt this secret. After you add the laptop recipient, both keys can decrypt the same file. Until then, a `sandy` activation that installs this secret will fail.