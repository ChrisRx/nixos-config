# The system drive: GPT on the NVMe with an unencrypted ESP for systemd-boot,
# then LUKS holding a single ext4 root. Same layout as hosts/cube. ext4 keeps
# containerd off ZFS.
#
# This file is safe to reinstall with: it never touches the HDD pool.
{
  disko.devices.disk.system = {
    type = "disk";
    # PLACEHOLDER until set-disks.sh fills it in from the machine. The unit
    # ships with a second NVMe (the 128GB system disk), so nvme0n1 is not
    # guaranteed to be the 9100.
    device = "/dev/disk/by-id/nvme-REPLACE_ME";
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
