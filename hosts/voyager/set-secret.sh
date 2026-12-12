#!/usr/bin/env bash
# Store one secret in voyager's encrypted secrets file without it touching
# the command line or shell history.
#
#   hosts/voyager/set-secret.sh tailscale/auth_key
#
# The name is a path into the file: a/b becomes ["a"]["b"]. Deploy afterwards.
set -euo pipefail

host=voyager
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}
name=${1:?usage: set-secret.sh <group/name>}

if [ -z "${IN_BOOTSTRAP_SHELL:-}" ]; then
  exec env IN_BOOTSTRAP_SHELL=1 nix shell nixpkgs#sops nixpkgs#jq -c bash "$0" "$@"
fi

cd "$secrets_repo" 2>/dev/null || { echo "missing $secrets_repo" >&2; exit 1; }
[ -f "$host.yaml" ] || { echo "missing $secrets_repo/$host.yaml" >&2; exit 1; }

read -rsp "Value for $name: " value && echo
[ -n "$value" ] || { echo "empty, nothing stored" >&2; exit 1; }

path=$(printf '%s' "$name" | jq -Rr 'split("/") | map("[" + (. | @json) + "]") | join("")')
sops set "$host.yaml" "$path" "$(printf '%s' "$value" | jq -Rs .)"
unset value
echo "stored $name in $secrets_repo/$host.yaml"
