{
  config,
  lib,
  pkgs,
  ...
}:
# Garage: single-node S3 on the host. Velero and the git bundles write here,
# and a later rclone timer mirrors the buckets to R2.
#
# Metadata (LMDB) sits on the NVMe for speed, with periodic snapshots written
# to the pool. Object data sits on tank/garage.
let
  garage = config.services.garage.package;
  # Buckets that should exist. Access keys are created by hand, once:
  #   garage key create velero && garage bucket allow --read --write velero --key velero
  buckets = [
    "velero"
    "git-bundles"
  ];
in
{
  services.garage = {
    enable = true;
    package = pkgs.garage_2;
    environmentFile = config.sops.templates."garage.env".path;
    settings = {
      metadata_dir = "/var/lib/garage/meta";
      data_dir = "/tank/garage/data";
      metadata_snapshots_dir = "/tank/backup/garage-meta";
      metadata_auto_snapshot_interval = "6h";
      db_engine = "lmdb";

      # One node, one copy. Redundancy comes from raidz1 below and R2 above.
      replication_factor = 1;

      rpc_bind_addr = "127.0.0.1:3901";
      rpc_public_addr = "127.0.0.1:3901";

      s3_api = {
        s3_region = "garage";
        api_bind_addr = "[::]:3900";
      };
      admin.api_bind_addr = "127.0.0.1:3903";
    };
  };

  # A fixed user instead of the module's DynamicUser: the data directory is on
  # the pool, outside /var/lib, and needs a stable owner.
  users.users.garage = {
    isSystemUser = true;
    group = "garage";
  };
  users.groups.garage = { };

  systemd.services.garage = {
    after = [ "zfs-mount.service" ];
    # Never start against an unmounted pool and scatter data onto the root
    # filesystem.
    unitConfig.ConditionPathIsMountPoint = "/tank/garage";
    serviceConfig = {
      DynamicUser = false;
      User = "garage";
      Group = "garage";
    };
  };

  systemd.tmpfiles.rules = [
    "d /tank/garage/data 0700 garage garage -"
    "d /tank/backup/garage-meta 0700 garage garage -"
  ];

  # First-boot cluster layout and buckets. Idempotent: the layout is applied
  # only while the node has no role, and existing buckets are left alone.
  systemd.services.garage-init = {
    description = "Assign the Garage layout and create buckets";
    after = [ "garage.service" ];
    requires = [ "garage.service" ];
    wantedBy = [ "multi-user.target" ];
    path = [ garage ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      EnvironmentFile = config.sops.templates."garage.env".path;
    };
    environment.GARAGE_CONFIG_FILE = "/etc/garage.toml";
    script = ''
      for _ in $(seq 30); do
        garage status >/dev/null 2>&1 && break
        sleep 1
      done
      if garage status | grep -q "NO ROLE ASSIGNED"; then
        node=$(garage node id -q | cut -d@ -f1)
        garage layout assign -z home -c 20T "$node"
        garage layout apply --version 1
      fi
      for bucket in ${lib.concatStringsSep " " buckets}; do
        garage bucket info "$bucket" >/dev/null 2>&1 || garage bucket create "$bucket"
      done

      # The key the backup jobs use (backup.nix). Its ID and secret come from
      # the secrets file, so it is the same key after a reinstall.
      key_id=$(cat ${config.sops.secrets."backup/garage_key_id".path})
      if ! garage key info "$key_id" >/dev/null 2>&1; then
        garage key import --yes -n backup "$key_id" \
          "$(cat ${config.sops.secrets."backup/garage_secret".path})"
      fi
      for bucket in ${lib.concatStringsSep " " buckets}; do
        garage bucket allow --read --write "$bucket" --key "$key_id" >/dev/null
      done
    '';
  };

  # S3 API, for the LAN and for pods.
  networking.firewall.allowedTCPPorts = [ 3900 ];
}
