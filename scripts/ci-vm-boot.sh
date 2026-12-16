#! /usr/bin/env bash
# Build the test VM appliance and wait until it reaches multi-user
# shellcheck shell=bash
set -euo pipefail

attr=${1:-test-vm}
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

boot_timeout=600
if [ -e /dev/kvm ]; then
  printf 'KVM available\n'
  boot_timeout=300
else
  printf 'KVM not available; using a longer boot timeout\n'
fi

printf 'Building VM %s\n' "$attr"
out=$(
  nix build --accept-flake-config --extra-experimental-features 'nix-command flakes' \
    --no-link --print-out-paths ".#nixosConfigurations.${attr}.config.system.build.vm"
)

run=""
for candidate in "$out"/bin/run-*-vm; do
  if [ -x "$candidate" ]; then
    run=$candidate
    break
  fi
done
if [ -z "$run" ]; then
  printf 'Could not find a VM runner under %s\n' "$out/bin" >&2
  exit 1
fi

log=$(mktemp)
workdir=$(mktemp -d)
fifo=$workdir/stdin
mkfifo "$fifo"
printf 'Starting %s\n' "$run"
# graphics = false already passes -nographic, so the serial console is stdio
# O_RDWR open does not block. A write-only open would wait for a reader, and
# the reader would wait for a writer.
# The open fd keeps QEMU from seeing EOF on the monitor.
# Disk image and QEMU temp files stay out of the repo
export TMPDIR="$workdir"
export USE_TMPDIR=1
export NIX_DISK_IMAGE="$workdir/nixos.qcow2"
exec 3<>"$fifo"
timeout "${boot_timeout}s" "$run" <&3 >"$log" 2>&1 &
vm_pid=$!

# Invoked from the EXIT trap
# shellcheck disable=SC2329
cleanup() {
  if kill -0 "$vm_pid" 2>/dev/null; then
    kill "$vm_pid" 2>/dev/null || true
    wait "$vm_pid" 2>/dev/null || true
  fi
  exec 3>&- || true
  rm -f "$log"
  rm -rf "$workdir"
}
trap cleanup EXIT

polls=$((boot_timeout / 2))
i=0
while [ "$i" -lt "$polls" ]; do
  if grep -qE 'login:|Reached target Multi-User|Reached target Graphical|Started greetd|Started wayvnc' "$log"; then
    printf 'VM boot succeeded\n'
    exit 0
  fi
  if ! kill -0 "$vm_pid" 2>/dev/null; then
    printf 'QEMU exited early\n' >&2
    tail -n 80 "$log" >&2 || true
    exit 1
  fi
  sleep 2
  i=$((i + 1))
done

printf 'Timed out waiting for the VM to boot\n' >&2
tail -n 120 "$log" >&2 || true
exit 1
