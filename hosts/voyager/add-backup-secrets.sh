#!/usr/bin/env bash
# Create the secrets the offsite backup needs (backup.nix) and store them in
# the private secrets file. Safe to re-run: existing values are kept.
#
#   hosts/voyager/add-backup-secrets.sh <r2-env-file>
#
# The env file supplies R2_ACCOUNT_ID, R2_ACCESS_KEY_ID and
# R2_SECRET_ACCESS_KEY. Everything else is generated here:
#   backup/crypt_password        encrypts what is stored on R2
#   backup/garage_key_id|secret  the backup jobs' key on the local Garage
#   backup/secrets_repo_key_b64  read-only deploy key for the secrets repo
set -euo pipefail

host=voyager
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}
dir="$HOME/.local/share/nixos-bootstrap/$host"
r2_env=${1:?usage: add-backup-secrets.sh <r2-env-file>}

if [ -z "${IN_BOOTSTRAP_SHELL:-}" ]; then
  exec env IN_BOOTSTRAP_SHELL=1 nix shell \
    nixpkgs#sops nixpkgs#jq nixpkgs#openssl nixpkgs#openssh nixpkgs#yq-go \
    -c bash "$0" "$@"
fi

[ -f "$r2_env" ] || { echo "missing $r2_env" >&2; exit 1; }
# shellcheck disable=SC1090
set -a && . "$r2_env" && set +a
: "${R2_ACCOUNT_ID:?not set in $r2_env}" "${R2_ACCESS_KEY_ID:?}" "${R2_SECRET_ACCESS_KEY:?}"

cd "$secrets_repo"
[ -f "$host.yaml" ] || { echo "missing $secrets_repo/$host.yaml" >&2; exit 1; }
umask 077
mkdir -p "$dir"

# Key names are not encrypted, so presence can be checked without decrypting.
has() { yq -e ".$1 | has(\"$2\")" "$host.yaml" >/dev/null 2>&1; }
put() { sops set "$host.yaml" "[\"$1\"][\"$2\"]" "$(printf '%s' "$3" | jq -Rs .)"; }
keep() {
  if has "$1" "$2"; then echo "kept    $1/$2"; else put "$1" "$2" "$3" && echo "stored  $1/$2"; fi
}

put r2 account_id "$R2_ACCOUNT_ID" && echo "stored  r2/account_id"
put r2 access_key_id "$R2_ACCESS_KEY_ID" && echo "stored  r2/access_key_id"
put r2 secret_access_key "$R2_SECRET_ACCESS_KEY" && echo "stored  r2/secret_access_key"

keep backup crypt_password "$(openssl rand -base64 36 | tr -d '\n')"
keep backup garage_key_id "GK$(openssl rand -hex 12)"
keep backup garage_secret "$(openssl rand -hex 32)"

key="$dir/secrets_repo_deploy_key"
[ -f "$key" ] || ssh-keygen -q -t ed25519 -N "" -C "backup@$host" -f "$key"
keep backup secrets_repo_key_b64 "$(base64 -w0 "$key")"

echo
echo "If not done yet, register the read-only deploy key on the secrets repo:"
echo "  gh repo deploy-key add $key.pub --repo ChrisRx/nixos-secrets --title backup-$host"
echo
echo "The crypt password needs no separate offline copy. It is in the secrets"
echo "repo, and that repo's bundle goes to R2 outside the crypt layer. The age"
echo "key and the R2 credential are the two things to keep offline."
