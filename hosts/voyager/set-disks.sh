#!/usr/bin/env bash
# Read the disk IDs from the machine itself and write them to the private
# secrets repo as <host>-disks.nix (they contain drive serial numbers, so they
# stay out of this repo). Run while the target is in the installer:
#
#   hosts/voyager/set-disks.sh nixos@<installer-ip>
#
# Picks the Samsung NVMe as the system drive and the five SATA drives as the
# pool, shows them, and writes the file. Aborts without writing if it does
# not find exactly one and exactly five.
set -euo pipefail

host=voyager
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}
out="$secrets_repo/$host-disks.nix"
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

[ -d "$secrets_repo" ] || { echo "missing $secrets_repo: run bootstrap-secrets.sh first" >&2; exit 1; }

{
  echo "# Disk IDs for $host. Kept here, not in nixos-config, because they contain"
  echo "# the drive serial numbers. Written by hosts/$host/set-disks.sh and read by"
  echo "# hosts/$host/install.sh at install time."
  echo "{"
  echo "  $host.disks = {"
  echo "    system = \"/dev/disk/by-id/$nvme\";"
  echo "    pool = ["
  sed 's|.*|      "/dev/disk/by-id/&"|' <<<"$hdds"
  echo "    ];"
  echo "  };"
  echo "}"
} >"$out"

echo "wrote $out"
