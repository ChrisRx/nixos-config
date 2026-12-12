{ config, ... }:
# The host's side of monitoring. Prometheus and Grafana run in the cluster
# (the `monitoring` app in the cluster repo); what is here is what only the
# host can provide.
#
# Exporters, scraped by Prometheus at this machine's address. Their ports are
# not opened in the firewall: pods reach them over the trusted Cilium
# interfaces, the LAN does not.
#   9100  node      CPU, memory, disks, network, ZFS ARC, systemd unit states
#   9633  smartctl  SMART health and attributes for every drive
#   9134  zfs       pool and dataset usage and health
#   4000  blocky    (already serving metrics, see blocky.nix)
#
# Secrets, rendered as Kubernetes Secrets into the cluster.
{
  services.prometheus.exporters = {
    node = {
      enable = true;
      port = 9100;
      # Unit states let alerts fire on a failed backup job or service.
      enabledCollectors = [ "systemd" ];
    };
    smartctl = {
      enable = true;
      port = 9633;
    };
    zfs = {
      enable = true;
      port = 9134;
    };
  };

  sops.secrets."grafana/admin_password" = { };
  # Where alerts are sent: a full ntfy topic URL, e.g.
  # https://ntfy.sh/<long-random-topic>. Whoever knows the URL can read and
  # post to the topic, so it is kept with the secrets.
  sops.secrets."ntfy/url" = { };

  sops.templates."monitoring-secrets.yaml" = {
    path = "/var/lib/rancher/k3s/server/manifests/monitoring-secrets.yaml";
    content = ''
      apiVersion: v1
      kind: Namespace
      metadata:
        name: monitoring
      ---
      apiVersion: v1
      kind: Secret
      metadata:
        name: grafana-admin
        namespace: monitoring
      stringData:
        admin-user: admin
        admin-password: "${config.sops.placeholder."grafana/admin_password"}"
      ---
      apiVersion: v1
      kind: Secret
      metadata:
        name: alertmanager-ntfy
        namespace: monitoring
      stringData:
        url: "${config.sops.placeholder."ntfy/url"}?template=alertmanager"
    '';
  };
}
