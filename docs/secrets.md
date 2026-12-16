# Secrets (sops-nix)

The Google Geolocation API key for GeoClue on `sandy` is stored in `secrets/google-geolocation-key.yaml` (encrypted with [sops](https://github.com/getsops/sops) and [age](https://github.com/FiloSottile/age)).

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

GitHub Actions uses repository secret `SOPS_AGE_KEY` (post-quantum age identity matching the `age1pq1…` CI recipient in `.sops.yaml`). The encrypted file contains a placeholder value so builds succeed without the real Google secret. Add the secret in GitHub repository settings (see maintainers); CI boot tests use the `test` host only and do not require decrypting this file.