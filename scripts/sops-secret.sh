#!/usr/bin/env bash
# Create or edit a named sops secret in this repo.
#
# Usage: sudo ./scripts/sops-secret.sh <name>
#
# <name> is the secrets/<name>.yaml file (no path, no .yaml). The script:
#   1. Creates /persist/sops/age/key.txt with age-keygen -pq if it is missing
#   2. Adds that public recipient to .sops.yaml if it is not already there
#   3. Creates secrets/<name>.yaml or rekeys and opens the existing file
#
# The editor is where the secret value is entered. This script does not take
# the value on the command line and does not print the private key.
# shellcheck shell=bash
set -euo pipefail

name="${1:?usage: scripts/sops-secret.sh <name>}"
if [[ "$name" == */* || "$name" == *.* ]]; then
  echo "Pass a secret name such as google-geolocation-key, not a path." >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

key_dir="${SOPS_AGE_DIR:-/persist/sops/age}"
key_file="${key_dir}/key.txt"
rules=".sops.yaml"
secret_file="secrets/${name}.yaml"
marker="          # sandy:"

if [[ ! -f "$key_file" ]]; then
  install -d -m 700 "$key_dir"
  age-keygen -pq -o "$key_file"
  chmod 600 "$key_file"
fi

pub="$(age-keygen -y "$key_file")"
if ! grep -Fq -- "$pub" "$rules"; then
  awk -v pub="$pub" -v marker="$marker" '
    index($0, marker) == 1 && !done {
      print "          - " pub
      done = 1
    }
    { print }
    END {
      if (!done) {
        print "          - " pub
      }
    }
  ' "$rules" >"${rules}.tmp"
  mv "${rules}.tmp" "$rules"
fi

export SOPS_AGE_KEY_FILE="$key_file"
if [[ ! -f "$secret_file" ]]; then
  tmp="$(mktemp)"
  printf '%s\n' 'key: ""' | sops --encrypt --input-type yaml --output-type yaml \
    --filename-override "$secret_file" /dev/stdin >"$tmp"
  mv "$tmp" "$secret_file"
else
  sops updatekeys -y "$secret_file"
fi

exec sops "$secret_file"
