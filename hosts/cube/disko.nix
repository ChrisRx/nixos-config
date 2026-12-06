# GPT on the NVMe drive: an unencrypted ESP for systemd-boot, then LUKS
# holding a single ext4 root. No swap.
#
# Check the device name from the installer (`lsblk`) before running
# nixos-anywhere. A /dev/disk/by-id/ path is more stable if you add disks later.
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/nvme0n1";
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
            # TRIM through to the SSD. Leaks which blocks are free, which is
            # an accepted tradeoff for a disk this size.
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
