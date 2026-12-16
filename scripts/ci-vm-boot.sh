#!/usr/bin/env bash
# Build a NixOS VM and wait for a login prompt (no Secure Boot / disko / LUKS).
set -euo pipefail

host="${1:-test}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

export NIX_CONFIG="${NIX_CONFIG:-} experimental-features = nix-command flakes"

echo "Building VM for host: $host"
out="$(nix build --accept-flake-config --print-out-paths \
  ".#nixosConfigurations.${host}.config.system.build.vm")"
run="$out/bin/run-${host}-vm"

if [[ ! -x "$run" ]]; then
  echo "Could not find VM runner at $run" >&2
  exit 1
fi

echo "Starting VM: $run"
rm -f /tmp/qemu-serial.log
touch /tmp/qemu-serial.log

# shellcheck disable=SC2064
timeout 300s "$run" -nographic \
  -serial file:/tmp/qemu-serial.log \
  -display none &
vm_pid=$!

cleanup() {
  kill "$vm_pid" 2>/dev/null || true
  wait "$vm_pid" 2>/dev/null || true
}
trap cleanup EXIT

for _ in $(seq 1 300); do
  if grep -qE 'login:|Started Login Service|Started greetd|Reached target (Multi-User|Graphical) Target|wayvnc' /tmp/qemu-serial.log 2>/dev/null; then
    echo "VM boot succeeded (login/greetd detected)"
    exit 0
  fi
  if ! kill -0 "$vm_pid" 2>/dev/null; then
    echo "QEMU exited early; serial log:" >&2
    tail -n 80 /tmp/qemu-serial.log >&2 || true
    exit 1
  fi
  sleep 2
done

echo "Timed out waiting for VM login prompt; serial log:" >&2
tail -n 120 /tmp/qemu-serial.log >&2 || true
exit 1