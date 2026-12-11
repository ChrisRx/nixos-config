# The system drive: GPT on the NVMe with an unencrypted ESP for systemd-boot,
# then LUKS holding a single ext4 root. Same layout as hosts/cube. ext4 keeps
# containerd off ZFS.
#
# This file is safe to reinstall with: it never touches the HDD pool.
{ config, ... }:
{
  disko.devices.disk.system = {
    type = "disk";
    # The real ID comes from a private file at install time (see disks.nix).
    device = config.voyager.disks.system;
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        luks = {
          size = "100%";
          content = {
            type = "luks";
            name = "cryptroot";
            # Read only while formatting. nixos-anywhere copies it onto the
            # installer with --disk-encryption-keys, and it never enters the
            # nix store or the installed system.
            passwordFile = "/tmp/disk.key";
            settings.allowDiscards = true;
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };
  };
}
