{ config, ... }:
# Secrets for single sign-on, rendered into the cluster as Kubernetes Secrets.
# Authelia itself is in the cluster repo (workloads/authelia); create the
# values with hosts/voyager/authelia-secrets.sh.
#
#   authelia/authelia        Authelia's own keys, its login database and the
#                            digests of the client secrets below
#   monitoring/grafana-oidc  the secret Grafana presents when it logs a user in
#   argocd/argocd-oidc       the same for Argo CD
#   headlamp/headlamp-oidc   the same for Headlamp, with the rest of its
#                            sign-on settings, which its chart reads from
#                            one Secret
#
# Values that span several lines (the signing key, the login database) are
# stored base64-encoded and go into `data`, where one line is the format.
let
  s = name: config.sops.placeholder."authelia/${name}";
in
{
  sops.secrets = {
    "authelia/jwt_secret" = { };
    "authelia/session_secret" = { };
    "authelia/storage_encryption_key" = { };
    "authelia/oidc_hmac_secret" = { };
    "authelia/oidc_issuer_key_b64" = { };
    "authelia/users_database_b64" = { };
    "authelia/oidc_grafana_secret" = { };
    "authelia/oidc_grafana_digest" = { };
    "authelia/oidc_argocd_secret" = { };
    "authelia/oidc_argocd_digest" = { };
    "authelia/oidc_headlamp_secret" = { };
    "authelia/oidc_headlamp_digest" = { };
  };

  # The Kubernetes API server checks sign-on tokens against Authelia's
  # published keys, so this machine has to find Authelia by name. Its own
  # resolver is the router, which does not know the name.
  networking.hosts."10.100.20.50" = [ "auth.home.chrisrx.dev" ];

  sops.templates."auth-secrets.yaml" = {
    path = "/var/lib/rancher/k3s/server/manifests/auth-secrets.yaml";
    content = ''
      apiVersion: v1
      kind: Namespace
      metadata:
        name: authelia
      ---
      apiVersion: v1
      kind: Secret
      metadata:
        name: authelia
        namespace: authelia
      stringData:
        jwt_secret: "${s "jwt_secret"}"
        session_secret: "${s "session_secret"}"
        storage_encryption_key: "${s "storage_encryption_key"}"
        oidc_hmac_secret: "${s "oidc_hmac_secret"}"
        oidc_grafana_digest: '${s "oidc_grafana_digest"}'
        oidc_argocd_digest: '${s "oidc_argocd_digest"}'
        oidc_headlamp_digest: '${s "oidc_headlamp_digest"}'
      data:
        oidc_issuer_key.pem: ${s "oidc_issuer_key_b64"}
        users_database.yml: ${s "users_database_b64"}
      ---
      apiVersion: v1
      kind: Secret
      metadata:
        name: grafana-oidc
        namespace: monitoring
      stringData:
        GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET: "${s "oidc_grafana_secret"}"
      ---
      apiVersion: v1
      kind: Secret
      metadata:
        name: argocd-oidc
        namespace: argocd
        labels:
          app.kubernetes.io/part-of: argocd
      stringData:
        clientSecret: "${s "oidc_argocd_secret"}"
      ---
      apiVersion: v1
      kind: Namespace
      metadata:
        name: headlamp
      ---
      apiVersion: v1
      kind: Secret
      metadata:
        name: headlamp-oidc
        namespace: headlamp
      stringData:
        OIDC_CLIENT_ID: headlamp
        OIDC_CLIENT_SECRET: "${s "oidc_headlamp_secret"}"
        OIDC_ISSUER_URL: https://auth.home.chrisrx.dev
        OIDC_SCOPES: openid,profile,email,groups
        OIDC_USE_PKCE: "true"
    '';
  };
}
