{ config, ... }:
# The Cloudflare API token cert-manager uses to prove control of the domain
# to Let's Encrypt (DNS-01), rendered into the cluster as a Secret. The token
# can edit DNS records in the one zone and nothing else.
#
# cert-manager itself, the issuer and the wildcard certificate are in the
# cluster repo.
{
  sops.secrets."cloudflare/api_token" = { };

  sops.templates."cert-manager-secrets.yaml" = {
    path = "/var/lib/rancher/k3s/server/manifests/cert-manager-secrets.yaml";
    content = ''
      apiVersion: v1
      kind: Namespace
      metadata:
        name: cert-manager
      ---
      apiVersion: v1
      kind: Secret
      metadata:
        name: cloudflare-api-token
        namespace: cert-manager
      stringData:
        api-token: "${config.sops.placeholder."cloudflare/api_token"}"
    '';
  };
}
