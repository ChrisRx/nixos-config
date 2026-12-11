{ lib, ... }:
# Which physical drives voyager is installed onto.
#
# The defaults are placeholders. The real IDs contain the drive serial
# numbers, so they live in a private file that set-disks.sh writes and
# install.sh adds to the build when it partitions. Nothing after the install
# needs them: partitions are found by label and the pool by name, so the
# system built from this repo alone is the same one.
{
  options.voyager.disks = {
    system = lib.mkOption {
      type = lib.types.str;
      default = "/dev/disk/by-id/nvme-REPLACE_ME";
      description = "The NVMe system drive, as a /dev/disk/by-id path.";
    };
    pool = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = map (n: "/dev/disk/by-id/ata-REPLACE_ME_${toString n}") (lib.range 1 5);
      description = "The five pool drives, as /dev/disk/by-id paths.";
    };
  };
}
