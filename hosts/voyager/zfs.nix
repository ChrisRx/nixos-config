{ pkgs, ... }:
# The `tank` pool (5x 8TB raidz1) and its upkeep. The pool is created once by
# disko-pool.nix and imported here on every boot.
{
  boot.supportedFilesystems = [ "zfs" ];
  # Random, fixed. ZFS records it in the pool to detect imports by another
  # machine.
  networking.hostId = "5c1e7a2d";

  boot.zfs.extraPools = [ "tank" ];
  boot.zfs.forceImportRoot = false;

  # IOMMU passthrough. N5-series machines have corrupted SATA data silently
  # when the IOMMU hands a device a very high DMA address (the firmware
  # enables a root-port feature that reuses the upper address bits). The
  # kernel already forces the JMicron SATA controller to 32-bit DMA, which
  # avoids it; passthrough keeps every device on plain physical addresses as a
  # second layer. Cost: no DMA isolation between devices. Drop both once the
  # kernel carries the root-port quirk.
  boot.kernelParams = [ "iommu=pt" ];

  # 16GiB ARC ceiling. The default (half of RAM) would compete with the GPU,
  # which is given up to 96GiB of the same memory in gpu.nix.
  boot.extraModprobeConfig = ''
    options zfs zfs_arc_max=17179869184
  '';

  services.zfs.autoScrub = {
    enable = true;
    pools = [ "tank" ];
    interval = "monthly";
  };
  services.zfs.zed.settings = {
    ZED_NOTIFY_VERBOSE = true;
  };

  # SMART on every drive it finds: a short self-test nightly at 02:00 and a
  # long one on the 15th of each month at 03:00. The pool scrub runs on the
  # 1st, so the two full-surface reads are two weeks apart.
  services.smartd = {
    enable = true;
    defaults.monitored = "-a -o on -s (S/../.././02|L/../15/./03)";
  };

  services.sanoid = {
    enable = true;
    templates.default = {
      hourly = 24;
      daily = 14;
      monthly = 3;
      autosnap = true;
      autoprune = true;
    };
    datasets."tank/backup".useTemplate = [ "default" ];
    datasets."tank/garage".useTemplate = [ "default" ];
  };

  # The k3s datastore (sqlite) lives on the single NVMe. Copy it to the pool
  # nightly, together with the server token needed to reuse it.
  systemd.services.k3s-db-backup = {
    description = "Back up the k3s datastore to the pool";
    after = [ "zfs-mount.service" ];
    unitConfig.ConditionPathIsMountPoint = "/tank/backup";
    unitConfig.ConditionPathExists = "/var/lib/rancher/k3s/server/db/state.db";
    serviceConfig.Type = "oneshot";
    path = [ pkgs.sqlite ];
    script = ''
      install -d -m 0700 /tank/backup/k3s
      sqlite3 /var/lib/rancher/k3s/server/db/state.db ".backup '/tank/backup/k3s/state.db.new'"
      mv /tank/backup/k3s/state.db.new /tank/backup/k3s/state.db
      install -m 0600 /var/lib/rancher/k3s/server/token /tank/backup/k3s/token
    '';
  };
  systemd.timers.k3s-db-backup = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "03:30";
      Persistent = true;
    };
  };
}
