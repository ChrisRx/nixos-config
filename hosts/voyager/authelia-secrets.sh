#!/usr/bin/env bash
# Secrets for Authelia, the single sign-on service (auth.nix and the cluster
# repo's workloads/authelia). Stored in the private secrets file.
#
#   hosts/voyager/authelia-secrets.sh            create whatever is missing
#   hosts/voyager/authelia-secrets.sh password   set a new login password
#
# The first form is safe to re-run: existing values are kept. It creates the
# signing keys, a random secret per single sign-on client, and a login with a
# random initial password. Read that password with:
#
#   sops -d --extract '["authelia"]["initial_password"]' voyager.yaml
#
# The second form asks for a password and replaces the stored login. Deploy
# afterwards (hosts/voyager/deploy.sh), then restart Authelia:
#
#   kubectl -n authelia rollout restart deploy/authelia
set -euo pipefail

host=voyager
user=chris
secrets_repo=${NIXOS_SECRETS:-$HOME/src/ChrisRx/nixos-secrets}
mode=${1:-init}

if [ -z "${IN_BOOTSTRAP_SHELL:-}" ]; then
  exec env IN_BOOTSTRAP_SHELL=1 nix shell \
    nixpkgs#sops nixpkgs#jq nixpkgs#openssl nixpkgs#yq-go nixpkgs#authelia \
    -c bash "$0" "$@"
fi

cd "$secrets_repo"
[ -f "$host.yaml" ] || { echo "missing $secrets_repo/$host.yaml" >&2; exit 1; }
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

has() { yq -e ".authelia | has(\"$1\")" "$host.yaml" >/dev/null 2>&1; }
put() { sops set "$host.yaml" "[\"authelia\"][\"$1\"]" "$(printf '%s' "$2" | jq -Rs .)"; }
keep() {
  if has "$1"; then echo "kept    authelia/$1"; else put "$1" "$2" && echo "stored  authelia/$1"; fi
}
random() { openssl rand -base64 48 | tr -d '/+=\n' | cut -c1-"${1:-64}"; }
digest() { authelia crypto hash generate "$@" | sed -n 's/^Digest: //p'; }

# The login: one user in Authelia's file format, stored base64-encoded so it
# fits a Secret's data field as one line.
store_user() {
  hash=$(digest argon2 --password "$1")
  users="users:
  $user:
    disabled: false
    displayname: \"$user\"
    password: \"$hash\"
    email: $user@home.chrisrx.dev
    groups:
      - admins
"
  put users_database_b64 "$(printf '%s' "$users" | base64 -w0)"
}

if [ "$mode" = password ]; then
  while :; do
    read -rsp "New password for $user: " p1 && echo
    read -rsp "again: " p2 && echo
    [ -n "$p1" ] && [ "$p1" = "$p2" ] && break
    echo "empty or mismatched, try again"
  done
  store_user "$p1"
  unset p1 p2
  # The initial password no longer opens anything.
  put initial_password "(replaced by authelia-secrets.sh password)"
  echo "stored  authelia/users_database_b64"
  echo
  echo "To apply it, from the nixos-config root:"
  echo "  hosts/voyager/deploy.sh"
  echo "  kubectl --context voyager -n authelia rollout restart deploy/authelia"
  exit 0
fi

keep jwt_secret "$(random)"
keep session_secret "$(random)"
keep storage_encryption_key "$(random)"
keep oidc_hmac_secret "$(random)"

if has oidc_issuer_key_b64; then
  echo "kept    authelia/oidc_issuer_key_b64"
else
  authelia crypto pair rsa generate --bits 4096 --directory "$work" >/dev/null
  put oidc_issuer_key_b64 "$(base64 -w0 "$work/private.pem")"
  echo "stored  authelia/oidc_issuer_key_b64"
fi

# Each client's secret is stored twice: as is, for the application that logs
# in with it, and as a digest, which is all Authelia itself keeps.
for client in grafana argocd headlamp; do
  if has "oidc_${client}_secret"; then
    echo "kept    authelia/oidc_${client}_secret"
  else
    secret=$(random 48)
    put "oidc_${client}_secret" "$secret"
    put "oidc_${client}_digest" "$(digest pbkdf2 --variant sha512 --password "$secret")"
    echo "stored  authelia/oidc_${client}_secret and its digest"
  fi
done

if has users_database_b64; then
  echo "kept    authelia/users_database_b64"
else
  initial=$(random 24)
  store_user "$initial"
  put initial_password "$initial"
  echo "stored  authelia/users_database_b64 and authelia/initial_password"
fi
