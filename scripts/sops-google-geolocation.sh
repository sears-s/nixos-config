#! /usr/bin/env bash
# One-time laptop step: ML-KEM-768 + X25519 age identity, then encrypt the Google geolocation key
# shellcheck shell=bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"

# age -pq is on nixos-unstable. Re-exec so the system age is not required.
if [ "${SOPS_GEO_INNER:-}" != 1 ]; then
  exec nix shell --accept-flake-config --extra-experimental-features 'nix-command flakes' \
    github:NixOS/nixpkgs/nixos-unstable#age \
    github:NixOS/nixpkgs/nixos-unstable#sops \
    github:NixOS/nixpkgs/nixos-unstable#jq \
    --command env SOPS_GEO_INNER=1 bash "$0" "$@"
fi

age_identity=${AGE_IDENTITY_FILE:-/persist/sops/age/key.txt}
google_key_file=${GOOGLE_GEOLOCATION_KEY_FILE:-/persist/googleGeolocationKey}
secret_path=secrets/google-geolocation-key.yaml

if [ ! -r "$google_key_file" ]; then
  printf 'Cannot read %s. Run as root if that file is root-only.\n' "$google_key_file" >&2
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

recipients=$pub
for extra in "$@"; do
  case "$extra" in
  age1pq1*) recipients="${recipients},${extra}" ;;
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
jq -n --rawfile key "$google_key_file" '{key: ($key | sub("\n+$"; ""))}' >"$plain"
jq -e '.key | length > 0' "$plain" >/dev/null

cat >.sops.yaml <<EOF
# Rewritten by scripts/sops-google-geolocation.sh
creation_rules:
  - path_regex: secrets/[^/]+\\.yaml$
    age: "${recipients}"
EOF

install -d -m 0755 secrets
# filename-override matches creation_rules; the plaintext temp path would not
sops encrypt --age "$recipients" --filename-override "$secret_path" \
  --input-type yaml --output-type yaml "$plain" >"$encrypted"
install -m 0644 "$encrypted" "$secret_path"
chmod 0644 .sops.yaml

if [ -n "${SUDO_UID:-}" ]; then
  chown "$SUDO_UID:${SUDO_GID:-$SUDO_UID}" "$secret_path" .sops.yaml
fi

printf 'Encrypted %s for %s\n' "$secret_path" "$pub"
printf 'Age identity: %s\n' "$age_identity"
printf 'Commit .sops.yaml and %s, then nixos-rebuild switch.\n' "$secret_path"
printf 'Leave %s in place until geoclue is using the new URL.\n' "$google_key_file"
