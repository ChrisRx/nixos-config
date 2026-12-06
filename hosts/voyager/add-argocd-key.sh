#!/usr/bin/env bash
# Create the read-only deploy key Argo CD uses to pull the cluster repo, and
# store it in the private secrets repo. Run once, after
# bootstrap-secrets.sh. Safe to re-run: an existing key is reused.
set -euo pipefail

host=voyager
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}
dir="$HOME/.local/share/nixos-bootstrap/$host"
key="$dir/argocd_deploy_key"
secrets="$host.yaml"

if [ -z "${IN_BOOTSTRAP_SHELL:-}" ]; then
  exec env IN_BOOTSTRAP_SHELL=1 nix shell nixpkgs#sops nixpkgs#openssh nixpkgs#jq \
    -c bash "$0" "$@"
fi

cd "$secrets_repo" 2>/dev/null || { echo "missing $secrets_repo: run bootstrap-secrets.sh first" >&2; exit 1; }
[ -f "$secrets" ] || { echo "missing $secrets_repo/$secrets: run bootstrap-secrets.sh first" >&2; exit 1; }
umask 077
[ -f "$key" ] || ssh-keygen -q -t ed25519 -N "" -C "argocd@$host" -f "$key"

sops set "$secrets" '["argocd"]["deploy_key_b64"]' "$(base64 -w0 "$key" | jq -Rs .)"

echo "stored argocd/deploy_key_b64 in $secrets_repo/$secrets"
echo "add the public key to the cluster repo as a read-only deploy key:"
echo
echo "  gh repo deploy-key add $key.pub --repo ChrisRx/home-cluster --title argocd-$host"
