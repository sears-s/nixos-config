#! /usr/bin/env bash
# Encrypt one secret to the laptop ML-KEM-768 + X25519 age identity
# shellcheck shell=bash
# Usage: sops-secret.sh <name> [plaintext-file] [age1pq1 ...]
# Writes secrets/<name>.yaml with a single "key" value, and sets
# .sops.yaml recipients to this identity plus any age1pq1 arguments
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"

# age -pq is on nixos-unstable. Re-exec so the system age is not required
if [ "${SOPS_SECRET_INNER:-}" != 1 ]; then
  exec nix shell --accept-flake-config --extra-experimental-features 'nix-command flakes' \
    github:NixOS/nixpkgs/nixos-unstable#age \
    github:NixOS/nixpkgs/nixos-unstable#sops \
    github:NixOS/nixpkgs/nixos-unstable#jq \
    --command env SOPS_SECRET_INNER=1 bash "$0" "$@"
fi

if [ "$#" -lt 1 ]; then
  printf 'Usage: %s <name> [plaintext-file] [age1pq1 ...]\n' "$0" >&2
  exit 1
fi

name=$1
shift

case "$name" in
*[!a-z0-9-]* | -* | *- | '')
  printf 'Secret name must be lowercase words separated by hyphens: %s\n' "$name" >&2
  exit 1
  ;;
esac

age_identity=${AGE_IDENTITY_FILE:-/persist/sops/age/key.txt}
secret_path=secrets/$name.yaml
plaintext_file=

# A non-recipient argument is the plaintext path. Recipients follow it
if [ "$#" -gt 0 ]; then
  case "$1" in
  age1pq1*) ;;
  *)
    plaintext_file=$1
    shift
    ;;
  esac
fi

if [ -z "$plaintext_file" ]; then
  if [ -n "${SOPS_PLAINTEXT_FILE:-}" ]; then
    plaintext_file=$SOPS_PLAINTEXT_FILE
  elif [ "$name" = google-geolocation-key ]; then
    # The key is already at this path, so the name alone is enough
    plaintext_file=/persist/googleGeolocationKey
  else
    plaintext_file=/persist/sops/plain/$name
  fi
fi

if [ ! -r "$plaintext_file" ]; then
  printf 'Cannot read %s. Run as root if that file is root-only.\n' "$plaintext_file" >&2
  exit 1
fi

install -d -m 0700 "$(dirname "$age_identity")"
if [ ! -f "$age_identity" ]; then
  # stderr gets the public key when stdout is not a terminal; -y prints it below
  age-keygen -pq -o "$age_identity" >/dev/null 2>&1
  chmod 0600 "$age_identity"
fi

pub=$(age-keygen -y "$age_identity")
case "$pub" in
age1pq1*) ;;
*)
  printf 'Identity %s is not an age1pq1 recipient.\n' "$age_identity" >&2
  exit 1
  ;;
esac

# Recipients are this identity, then any extra age1pq1 arguments
recipients=$pub
for extra in "$@"; do
  case "$extra" in
  age1pq1*)
    case ",${recipients}," in
    *",${extra},"*) ;;
    *) recipients="${recipients},${extra}" ;;
    esac
    ;;
  *)
    printf 'Extra recipient must be an age1pq1 key: %s\n' "$extra" >&2
    exit 1
    ;;
  esac
done

umask 077
plain=$(mktemp)
encrypted=$(mktemp)
trap 'rm -f "$plain" "$encrypted"' EXIT
# sops-nix reads the value under "key"
jq -n --rawfile key "$plaintext_file" '{key: ($key | sub("\n+$"; ""))}' >"$plain"
if ! jq -e '.key | length > 0' "$plain" >/dev/null; then
  printf 'Plaintext file is empty: %s\n' "$plaintext_file" >&2
  exit 1
fi

install -d -m 0755 secrets
# filename-override matches creation_rules; the plaintext temp path would not
sops encrypt --age "$recipients" --filename-override "$secret_path" \
  --input-type yaml --output-type yaml "$plain" >"$encrypted"

# Write rules only after encrypt succeeds, so a failure leaves .sops.yaml alone
cat >.sops.yaml <<EOF
# Rewritten by scripts/sops-secret.sh
creation_rules:
  - path_regex: secrets/[^/]+\\.yaml$
    age: "${recipients}"
EOF
install -m 0644 "$encrypted" "$secret_path"
chmod 0644 .sops.yaml

if [ -n "${SUDO_UID:-}" ]; then
  chown "$SUDO_UID:${SUDO_GID:-$SUDO_UID}" "$secret_path" .sops.yaml
fi

printf 'Encrypted %s\n' "$secret_path"
printf 'Age identity: %s\n' "$age_identity"
printf 'Recipients start with %s\n' "${pub:0:12}"
printf 'Commit .sops.yaml and %s, then nixos-rebuild switch.\n' "$secret_path"
printf 'Leave %s in place until the service is using the new file.\n' "$plaintext_file"
