#!/usr/bin/env bash
# Set the console and sudo password for root and the user on voyager. Only
# its hash is stored, in the private secrets repo. Run it again to change the
# password, then deploy (or install).
set -euo pipefail

host=voyager
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}

if [ -z "${IN_BOOTSTRAP_SHELL:-}" ]; then
  exec env IN_BOOTSTRAP_SHELL=1 nix shell nixpkgs#sops nixpkgs#mkpasswd nixpkgs#jq \
    -c bash "$0" "$@"
fi

cd "$secrets_repo" 2>/dev/null || { echo "missing $secrets_repo: run bootstrap-secrets.sh first" >&2; exit 1; }
[ -f "$host.yaml" ] || { echo "missing $secrets_repo/$host.yaml: run bootstrap-secrets.sh first" >&2; exit 1; }

while :; do
  read -rsp "Console password for $host: " p1 && echo
  read -rsp "again: " p2 && echo
  [ -n "$p1" ] && [ "$p1" = "$p2" ] && break
  echo "empty or mismatched, try again"
done
hash=$(printf '%s' "$p1" | mkpasswd -m yescrypt -s)
unset p1 p2

sops set "$host.yaml" '["users"]["password_hash"]' "$(printf '%s' "$hash" | jq -Rs .)"
echo "stored users/password_hash in $secrets_repo/$host.yaml"
