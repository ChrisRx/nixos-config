{ config, lib, ... }:
# Argo CD bootstrap. Off until the first install has proven itself.
#
# To turn it on:
#   1. hosts/voyager/add-argocd-key.sh   (creates the deploy key, prints what
#                                         to add on GitHub)
#   2. set `enable = true` below and deploy
#
# From then on the cluster repo decides what runs. See its README.
let
  cfg = config.cluster.k3s.argocd;
in
{
  cluster.k3s.argocd = {
    enable = false;
    repoURL = "git@github.com:ChrisRx/home-cluster.git";
    address = "10.100.20.51";
  };

  # Argo CD's read-only credential for the private repo, handed to k3s as a
  # manifest. The key is stored base64-encoded in the secrets file so it fits the
  # Secret's `data` field as one line.
  sops.secrets."argocd/deploy_key_b64" = lib.mkIf cfg.enable { };
  sops.templates."argocd-repo.yaml" = lib.mkIf cfg.enable {
    path = "/var/lib/rancher/k3s/server/manifests/argocd-repo.yaml";
    content = ''
      apiVersion: v1
      kind: Namespace
      metadata:
        name: argocd
      ---
      apiVersion: v1
      kind: Secret
      metadata:
        name: repo-home-cluster
        namespace: argocd
        labels:
          argocd.argoproj.io/secret-type: repository
      stringData:
        type: git
        url: ${cfg.repoURL}
      data:
        sshPrivateKey: ${config.sops.placeholder."argocd/deploy_key_b64"}
    '';
  };
}
