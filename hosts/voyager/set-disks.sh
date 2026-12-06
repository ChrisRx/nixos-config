#!/usr/bin/env bash
# Fill the disk placeholders in disko-system.nix and disko-pool.nix from the
# machine itself. Run from the repo root while the target is in the installer:
#
#   hosts/voyager/set-disks.sh nixos@<installer-ip>
#
# Picks the Samsung NVMe as the system drive and the five SATA drives as the
# pool, shows them, and edits the two files. Aborts without editing if it does
# not find exactly one and exactly five.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# LISTING_FILE: a saved `ls /dev/disk/by-id/`, for testing without the machine.
if [ -n "${LISTING_FILE:-}" ]; then
  listing=$(cat "$LISTING_FILE")
else
  listing=$(ssh "${1:?usage: set-disks.sh <ssh-host>}" 'ls /dev/disk/by-id/')
fi

# Whole disks only. nvme-*_1 names are namespace aliases of the same drive.
nvme=$(grep -E '^nvme-Samsung' <<<"$listing" | grep -vE -- '-part[0-9]+$|_1$' || true)
hdds=$(grep -E '^ata-' <<<"$listing" | grep -vE -- '-part[0-9]+$' | sort || true)

echo "system drive:"
echo "${nvme:-  (none found)}" | sed 's/^/  /'
echo "pool drives:"
echo "${hdds:-  (none found)}" | sed 's/^/  /'

[ "$(grep -c . <<<"$nvme")" -eq 1 ] || { echo "expected exactly 1 Samsung NVMe" >&2; exit 1; }
[ "$(grep -c . <<<"$hdds")" -eq 5 ] || { echo "expected exactly 5 SATA drives" >&2; exit 1; }

sed -i -E "s|device = \"/dev/disk/by-id/nvme-[^\"]*\";|device = \"/dev/disk/by-id/$nvme\";|" \
  "$here/disko-system.nix"

block=$(sed 's|.*|    "/dev/disk/by-id/&"|' <<<"$hdds")
awk -v block="$block" '
  /^  disks = \[$/ { print; print block; skip = 1; next }
  skip && /^  \];$/ { skip = 0 }
  !skip { print }
' "$here/disko-pool.nix" >"$here/disko-pool.nix.new"
mv "$here/disko-pool.nix.new" "$here/disko-pool.nix"

echo "updated disko-system.nix and disko-pool.nix"
