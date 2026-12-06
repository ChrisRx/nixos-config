#!/usr/bin/env bash
# One-time secret generation for voyager. Run from the repo root, on the
# machine you install from. Safe to re-run: it never overwrites a key.
#
# Creates, outside the repo, in ~/.local/share/nixos-bootstrap/voyager:
#   extra-files/etc/ssh/ssh_host_ed25519_key           host key (sops identity)
#   extra-files/etc/secrets/initrd/ssh_host_ed25519_key  initrd SSH host key
#   extra-files/etc/zfs/keys/tank.key                  pool key
#   disk.key                                           LUKS passphrase (asked for)
# and, if you have none yet, your personal age key in
# ~/.config/sops/age/keys.txt. BACK THAT FILE UP OFFLINE: it decrypts
# everything.
#
#
# Writes, in the PRIVATE secrets repo (~/src/ChrisRx/nixos-secrets, or
# $NIXOS_SECRETS), never in this one:
#   .sops.yaml      recipients
#   voyager.yaml    encrypted secrets
set -euo pipefail

host=voyager
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}
dir="$HOME/.local/share/nixos-bootstrap/$host"
extra="$dir/extra-files"
age_keys="$HOME/.config/sops/age/keys.txt"
secrets="$secrets_repo/$host.yaml"

if [ -z "${IN_BOOTSTRAP_SHELL:-}" ]; then
  exec env IN_BOOTSTRAP_SHELL=1 nix shell \
    nixpkgs#age nixpkgs#ssh-to-age nixpkgs#sops nixpkgs#openssl nixpkgs#openssh \
    -c bash "$0" "$@"
fi

umask 077
mkdir -p "$dir" "$(dirname "$age_keys")" "$secrets_repo"
[ -d "$secrets_repo/.git" ] || git -C "$secrets_repo" init -q -b main .
# nixos-anywhere copies extra-files onto / with these modes, so the shared
# directories must stay world-readable. $dir itself (0700) keeps them private
# here.
install -d -m 0755 "$extra" "$extra/etc" "$extra/etc/ssh" "$extra/etc/zfs"
install -d -m 0700 "$extra/etc/secrets" "$extra/etc/secrets/initrd" "$extra/etc/zfs/keys"

[ -f "$age_keys" ] || age-keygen -o "$age_keys"
[ -f "$extra/etc/ssh/ssh_host_ed25519_key" ] ||
  ssh-keygen -q -t ed25519 -N "" -C "root@$host" -f "$extra/etc/ssh/ssh_host_ed25519_key"
[ -f "$extra/etc/secrets/initrd/ssh_host_ed25519_key" ] ||
  ssh-keygen -q -t ed25519 -N "" -C "initrd@$host" -f "$extra/etc/secrets/initrd/ssh_host_ed25519_key"
rm -f "$extra/etc/secrets/initrd/ssh_host_ed25519_key.pub"
[ -f "$extra/etc/zfs/keys/tank.key" ] ||
  openssl rand -hex 32 | tr -d '\n' >"$extra/etc/zfs/keys/tank.key"

chmod 0644 "$extra/etc/ssh/ssh_host_ed25519_key.pub"

# The LUKS passphrase you will type at every boot. Stored without a trailing
# newline, only for the installer to read.
if [ ! -f "$dir/disk.key" ]; then
  while :; do
    read -rsp "LUKS passphrase for $host: " p1 && echo
    read -rsp "again: " p2 && echo
    [ -n "$p1" ] && [ "$p1" = "$p2" ] && break
    echo "empty or mismatched, try again"
  done
  printf '%s' "$p1" >"$dir/disk.key"
  unset p1 p2
fi

user_pub=$(age-keygen -y "$age_keys")
host_pub=$(ssh-to-age <"$extra/etc/ssh/ssh_host_ed25519_key.pub")

cat >"$secrets_repo/.sops.yaml" <<YAML
keys:
  - &user $user_pub
  - &$host $host_pub
creation_rules:
  - path_regex: $host\.yaml\$
    key_groups:
      - age:
          - *user
          - *$host
YAML

if [ -f "$secrets" ]; then
  echo "$secrets exists, leaving it alone"
else
  cat >"$secrets" <<YAML
garage:
  rpc_secret: "$(openssl rand -hex 32)"
  admin_token: "$(openssl rand -base64 32)"
zfs:
  tank_key: "$(cat "$extra/etc/zfs/keys/tank.key")"
YAML
  (cd "$secrets_repo" && sops --encrypt --in-place "$host.yaml")
fi

echo "done: keys in $dir, recipients and secrets in $secrets_repo"
