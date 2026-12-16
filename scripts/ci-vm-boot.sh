#!/usr/bin/env bash
# Build a NixOS VM and wait for a login prompt (no Secure Boot / disko / LUKS).
set -euo pipefail

host="${1:-test}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

export NIX_CONFIG="${NIX_CONFIG:-} experimental-features = nix-command flakes"

boot_timeout=600
if [[ -e /dev/kvm ]]; then
  echo "KVM available; using shorter VM boot timeout"
  boot_timeout=300
else
  echo "KVM not available; allowing longer VM boot timeout (TCG)"
fi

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

# Let the NixOS VM runner own serial wiring; capture combined output locally.
timeout "${boot_timeout}s" "$run" -nographic > /tmp/qemu-serial.log 2>&1 &
vm_pid=$!

cleanup() {
  kill "$vm_pid" 2>/dev/null || true
  wait "$vm_pid" 2>/dev/null || true
}
trap cleanup EXIT

polls=$((boot_timeout / 2))
for _ in $(seq 1 "$polls"); do
  if grep -qE \
    'login:|Started Login Service|Started greetd|Started wayvnc|Reached target (Multi-User|Graphical) Target|^\[.*\] OK$' \
    /tmp/qemu-serial.log 2>/dev/null; then
    echo "VM boot succeeded (boot milestone in serial log)"
    exit 0
  fi
  if ! kill -0 "$vm_pid" 2>/dev/null; then
    echo "QEMU exited early; serial log:" >&2
    tail -n 80 /tmp/qemu-serial.log >&2 || true
    exit 1
  fi
  sleep 2
done

echo "Timed out waiting for VM boot milestone; serial log:" >&2
tail -n 120 /tmp/qemu-serial.log >&2 || true
exit 1