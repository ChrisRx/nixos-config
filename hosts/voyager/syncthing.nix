{ ... }:
# Syncthing: keeps folders on the laptop mirrored here. Files live on the
# laptop's own disk and work offline; this is the always-on copy.
#
# It only ever talks over the tailnet. Global discovery, relays, local
# announcements and NAT mapping are all off, so nothing about this machine is
# published anywhere. The laptop dials in by name; this side never dials out.
#
# Devices and folders are declared here and anything added in the web
# interface is reverted on restart. The interface listens on localhost only:
#   ssh -L 8384:127.0.0.1:8384 root@voyager   then open http://127.0.0.1:8384
{
  services.syncthing = {
    enable = true;
    openDefaultPorts = false;
    overrideDevices = true;
    overrideFolders = true;
    settings = {
      options = {
        globalAnnounceEnabled = false;
        localAnnounceEnabled = false;
        relaysEnabled = false;
        natEnabled = false;
        urAccepted = -1;
        crashReportingEnabled = false;
      };

      # A device ID is the hash of a public certificate, the same kind of
      # thing as an SSH public key.
      devices.fw13.id = "2PLQRKH-FGN562S-WDPBPRW-TA2PH3X-DWJ7QLY-4SO73GH-OOJBNJQ-ZNPQ4AV";

      folders.sync = {
        label = "sync";
        path = "/tank/sync/fw13";
        devices = [ "fw13" ];
        # Old versions of changed and deleted files are kept here for 30
        # days, thinning out as they age. A mirror copies mistakes too; this
        # and the ZFS snapshots are the way back.
        versioning = {
          type = "staggered";
          params = {
            cleanInterval = "3600";
            maxAge = "2592000";
          };
        };
      };
    };
  };

  systemd.services.syncthing = {
    after = [ "zfs-mount.service" ];
    # Never start against an unmounted pool and sync into the root filesystem.
    unitConfig.ConditionPathIsMountPoint = "/tank/sync";
  };

  systemd.tmpfiles.rules = [ "d /tank/sync/fw13 0700 syncthing syncthing -" ];

  services.sanoid.datasets."tank/sync".useTemplate = [ "default" ];
}
