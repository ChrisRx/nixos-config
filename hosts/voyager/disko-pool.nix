{ lib, ... }:
# The HDD pool: 5x 8TB in raidz1, natively encrypted.
#
# DESTRUCTIVE. Only the `voyager-install` flake output imports this file, and
# it is only for the very first install. Reinstalling onto a replaced NVMe
# uses plain `voyager`, which formats the system drive alone and imports the
# existing pool through boot.zfs.extraPools (see zfs.nix).
#
# Datasets carry ZFS-native mountpoints instead of disko mountpoints, so
# nothing here generates fileSystems entries and both flake outputs boot the
# same way.
let
  # PLACEHOLDERS until set-disks.sh fills them in from the machine. ata-*
  # names, not wwn-*, so a failed drive can be matched to the serial on its
  # label.
  disks = [
    "/dev/disk/by-id/ata-REPLACE_ME_1"
    "/dev/disk/by-id/ata-REPLACE_ME_2"
    "/dev/disk/by-id/ata-REPLACE_ME_3"
    "/dev/disk/by-id/ata-REPLACE_ME_4"
    "/dev/disk/by-id/ata-REPLACE_ME_5"
  ];
in
{
  disko.devices.disk = lib.listToAttrs (
    lib.imap1 (i: device: {
      name = "hdd${toString i}";
      value = {
        type = "disk";
        inherit device;
        content = {
          type = "gpt";
          partitions.zfs = {
            size = "100%";
            content = {
              type = "zfs";
              pool = "tank";
            };
          };
        };
      };
    }) disks
  );

  disko.devices.zpool.tank = {
    type = "zpool";
    mode = "raidz1";
    options = {
      ashift = "12";
      # Spinning disks: nothing to trim.
      autotrim = "off";
    };
    rootFsOptions = {
      mountpoint = "none";
      canmount = "off";
      compression = "zstd";
      atime = "off";
      xattr = "sa";
      acltype = "posixacl";
      dnodesize = "auto";
      # The key file lives on the LUKS root, so the one passphrase typed at
      # boot unlocks everything. nixos-anywhere places it on the installer
      # (--disk-encryption-keys) and on the installed system (--extra-files).
      # A copy is archived in the private secrets file under zfs/tank_key.
      encryption = "aes-256-gcm";
      keyformat = "hex";
      keylocation = "file:///etc/zfs/keys/tank.key";
    };
    datasets = {
      # Garage object data. Large records suit its 1MiB blocks, and Garage
      # compresses blocks itself.
      garage = {
        type = "zfs_fs";
        options = {
          mountpoint = "/tank/garage";
          recordsize = "1M";
          compression = "off";
        };
      };
      # Host-level backups of state that lives on the NVMe: the k3s datastore
      # and Garage metadata snapshots.
      backup = {
        type = "zfs_fs";
        options.mountpoint = "/tank/backup";
      };
      # Parent for per-volume datasets created by OpenEBS ZFS LocalPV.
      k8s = {
        type = "zfs_fs";
        options = {
          mountpoint = "none";
          canmount = "off";
        };
      };
    };
  };
}
