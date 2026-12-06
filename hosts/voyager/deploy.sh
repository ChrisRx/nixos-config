#!/usr/bin/env bash
# Deploy voyager: copy the encrypted secrets file from the private secrets
# repo onto the machine, then rebuild. Run from anywhere in this repo.
#
#   hosts/voyager/deploy.sh            switch (the default)
#   hosts/voyager/deploy.sh boot       any other nixos-rebuild action
#
# Secrets go first, so a config that uses a new secret finds it in place.
set -euo pipefail

host=voyager
target=${VOYAGER_TARGET:-root@10.100.20.10}
action=${1:-switch}
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}
repo=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)

[ -f "$secrets_repo/$host.yaml" ] || { echo "missing $secrets_repo/$host.yaml" >&2; exit 1; }
if [ -n "$(git -C "$secrets_repo" status --porcelain 2>/dev/null)" ]; then
  echo "note: $secrets_repo has uncommitted changes (deploying them anyway)"
fi

# Written beside the target and renamed, so the file is never half there.
ssh "$target" "install -d -m 0755 /var/lib/sops && umask 077 && cat >/var/lib/sops/$host.yaml.new && mv /var/lib/sops/$host.yaml.new /var/lib/sops/$host.yaml" \
  <"$secrets_repo/$host.yaml"

exec nixos-rebuild "$action" --flake "$repo#$host" --target-host "$target"
