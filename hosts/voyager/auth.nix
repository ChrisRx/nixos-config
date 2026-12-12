{ config, ... }:
# Secrets for single sign-on, rendered into the cluster as Kubernetes Secrets.
# Authelia itself is in the cluster repo (workloads/authelia); create the
# values with hosts/voyager/authelia-secrets.sh.
#
#   authelia/authelia        Authelia's own keys, its login database and the
#                            digests of the client secrets below
#   monitoring/grafana-oidc  the secret Grafana presents when it logs a user in
#   argocd/argocd-oidc       the same for Argo CD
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
  };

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
    '';
  };
}
