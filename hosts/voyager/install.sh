#!/usr/bin/env bash
# Install voyager with nixos-anywhere. Run from the repo root.
#
#   hosts/voyager/install.sh first     nixos@<installer-ip>
#   hosts/voyager/install.sh reinstall nixos@<installer-ip>
#
# first      Formats the NVMe AND creates the HDD pool. Destroys everything on
#            all six drives.
# reinstall  Formats the NVMe only and imports the existing pool. For a
#            replaced system drive or a deliberate rebuild.
#
# Both read the keys that bootstrap-secrets.sh left in
# ~/.local/share/nixos-bootstrap/voyager, and the encrypted secrets file from
# the private secrets repo (~/src/ChrisRx/nixos-secrets, or $NIXOS_SECRETS).
# The disk IDs come from <host>-disks.nix in that repo, written by
# set-disks.sh.
set -euo pipefail

host=voyager
mode=${1:-}
target=${2:-}
dir="$HOME/.local/share/nixos-bootstrap/$host"
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}
here=$(cd "$(dirname "$0")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)

case "$mode" in
first) attr="$host-install" ;;
reinstall) attr="$host" ;;
*) mode= ;;
esac
if [ -z "$mode" ] || [ -z "$target" ]; then
  sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
fi

for f in extra-files/etc/ssh/ssh_host_ed25519_key \
  extra-files/etc/secrets/initrd/ssh_host_ed25519_key extra-files/etc/zfs/keys/tank.key; do
  [ -f "$dir/$f" ] || { echo "missing $dir/$f: run bootstrap-secrets.sh first" >&2; exit 1; }
done
[ -f "$secrets_repo/$host.yaml" ] || {
  echo "missing $secrets_repo/$host.yaml: run bootstrap-secrets.sh first" >&2
  exit 1
}
if ! grep -q '^users:' "$secrets_repo/$host.yaml"; then
  echo "no console password in $secrets_repo/$host.yaml: run set-console-password.sh first" >&2
  exit 1
fi
disks="$secrets_repo/$host-disks.nix"
[ -f "$disks" ] || { echo "missing $disks: run set-disks.sh first" >&2; exit 1; }

# Build here, with the private disk IDs added to the configuration, and hand
# nixos-anywhere the results. The system closure is the same one the flake
# builds on its own; only the partitioning script needs the IDs.
build() {
  nix build --impure --no-link --print-out-paths --expr "
    let flake = builtins.getFlake \"$repo\";
    in (flake.nixosConfigurations.\"$attr\".extendModules {
      modules = [ $disks ];
    }).config.system.build.$1"
}
echo "building the partitioning script and the system..."
disko_script=$(build diskoScript)
system=$(build toplevel)

# The encrypted secrets file travels with the keys and lands where sops-nix
# reads it.
install -d -m 0755 "$dir/extra-files/var" "$dir/extra-files/var/lib" "$dir/extra-files/var/lib/sops"
install -m 0600 "$secrets_repo/$host.yaml" "$dir/extra-files/var/lib/sops/$host.yaml"

# The LUKS passphrase: the file bootstrap-secrets.sh left, or asked for now
# and removed again when this script ends.
passfile="$dir/disk.key"
if [ ! -f "$passfile" ]; then
  passfile=$(mktemp "$dir/disk.key.XXXXXX")
  trap 'rm -f "$passfile"' EXIT
  read -rsp "LUKS passphrase for $host: " pass && echo
  printf '%s' "$pass" >"$passfile"
  unset pass
fi

args=(
  --store-paths "$disko_script" "$system"
  --target-host "$target"
  --extra-files "$dir/extra-files"
  --disk-encryption-keys /tmp/disk.key "$passfile"
)
if [ "$mode" = first ]; then
  args+=(--disk-encryption-keys /etc/zfs/keys/tank.key "$dir/extra-files/etc/zfs/keys/tank.key")
  echo "This ERASES the NVMe and all five pool drives on $target."
else
  echo "This ERASES the NVMe on $target. The pool is left alone."
fi
read -rp "Type the hostname ($host) to continue: " answer
[ "$answer" = "$host" ] || { echo "aborted"; exit 1; }

# Anything after the target is passed through, e.g. --force-kexec.
nix run github:nix-community/nixos-anywhere -- "${args[@]}" "${@:3}"

if [ -f "$dir/disk.key" ]; then
  echo
  echo "Installed. $dir/disk.key holds your LUKS passphrase in plain text and"
  echo "is not needed again: a reinstall asks for it."
  read -rp "Delete it now? [Y/n] " answer
  case "$answer" in
  n | N) echo "kept" ;;
  *) rm -f "$dir/disk.key" && echo "deleted" ;;
  esac
fi
