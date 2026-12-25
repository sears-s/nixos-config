# Nix Config

## Installation

Mount the minimal ISO. Escalate privileges:

```bash
sudo -i
```

Connect to WiFi if needed:

```bash
systemctl start wpa_supplicant
wpa_cli
add_network
set_network 0 ssid "{ssid}"
set_network 0 psk "{password}"
set_network 0 key_mgmt WPA-PSK
enable_network 0
quit
```

Set `root` password with `passwd` to continue installation over SSH.
Clone this repository:

```bash
git clone https://github.com/sears-s/nixos-config.git
cd nixos-config
```

If RAM is less than 4GB, a temporary swap with an external disk may be needed:

```bash
./scripts/make_swap.sh <external_disk> 8G
```

Run the installer for the desired configuration:

```bash
./scripts/install.sh <hostname>
```

## Secrets

Encrypted secrets live in the private `sears-s/nix-secrets` repository.
That repository has no flake. Hosts decrypt with an age identity from
`nixos/nix-secrets.nix`. Auto-upgrade fetches the private repo with a
deploy key.

On impermanent hosts, keep the identity and deploy key under
`/persist/nix-secrets`. Otherwise use `/var/lib/nix-secrets`.

### Age identity

Create the directory, then generate a PQ identity or restore an
existing one to the same path, owner, and mode:

```bash
sudo mkdir -p /persist/nix-secrets
sudo nix-secrets keygen -o /persist/nix-secrets/identities.txt
sudo chown root:root /persist/nix-secrets/identities.txt
sudo chmod 0600 /persist/nix-secrets/identities.txt
```

If `nix-secrets` is not installed yet:

```bash
sudo nix run github:unnamed-systems/nix-secrets -- keygen \
  -o /persist/nix-secrets/identities.txt
```

The public key is the `# public key: age1pq1...` line in that file.
List that recipient in `security.nix-secrets.defaultRecipients` in
`nixos/nix-secrets.nix`. Commit only the public key.

### Deploy key

```bash
sudo ssh-keygen -t ed25519 -N "" -f /persist/nix-secrets/deploy_key
```

Add `deploy_key.pub` as a read-only deploy key on `sears-s/nix-secrets`.

### Editing secrets

Clone the private repo to the `storagePath` used by this config:

```bash
git clone git@github.com:sears-s/nix-secrets.git ~/proj/nix-secrets
```

From `~/proj/nixos-config`, edit a secret declared for that host:

```bash
nix run github:unnamed-systems/nix-secrets -- edit \
  --flake .#<host> <secret-name>
```

Commit and push the `.enc` file to `sears-s/nix-secrets`, then update
the flake input:

```bash
nix flake update secrets
```

### First rebuild

Before `programs.ssh` is active, fetch the private input with the
deploy key:

```bash
sudo GIT_SSH_COMMAND="ssh -i /persist/nix-secrets/deploy_key \
  -o IdentitiesOnly=yes" \
  nixos-rebuild switch \
  --flake /home/sears/proj/nixos-config/ \
  --accept-flake-config
```

Later switches use `deploy_key` automatically through `programs.ssh`.

## Secure Boot

1. Disable secure boot in the BIOS
1. Disable the secure boot module in `flake.nix`
1. Boot into the ISO and follow the instructions above to install NixOS to the drive
1. Enable secure boot setup mode in the BIOS (may involve resetting secure boot)
1. Boot into NixOS and run `sudo ./scripts/secure_boot.sh`
1. Enable the secure boot module in `flake.nix`
1. Enable secure boot in the BIOS
1. Boot back into NixOS and verify secure boot is enabled with `sudo bootctl status`

## Pre-Commit Checks

To run the checks without changing any files:

```bash
nix flake check --accept-flake-config
```

To install the hook and run the checks with formatters modifying files:

```bash
nix develop --accept-flake-config
pre-commit run -a
```

## Commands

If getting a database error for `command-not-found`:

```bash
sudo nix-channel --update
```
