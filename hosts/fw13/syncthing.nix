{ username, ... }:
# Syncthing: mirrors ~/sync to voyager. The files stay on this disk and work
# offline; changes are sent whenever voyager is reachable over the tailnet.
#
# Global discovery, relays, local announcements and NAT mapping are off. This
# side dials voyager by its tailnet name and nothing else.
#
# Devices and folders are declared here; anything added in the web interface
# (http://127.0.0.1:8384) is reverted on restart.
{
  services.syncthing = {
    enable = true;
    user = username;
    group = "users";
    dataDir = "/home/${username}";
    configDir = "/home/${username}/.config/syncthing";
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
      devices.voyager = {
        id = "Q6N3RVE-BKKGRRV-H5ZXPU7-3YT7FSO-KKPBNCD-Q5UEXKZ-QGZT4AD-3GU7QA7";
        addresses = [
          "tcp://voyager:22000"
          "quic://voyager:22000"
        ];
      };

      folders.sync = {
        label = "sync";
        path = "/home/${username}/sync";
        devices = [ "voyager" ];
      };
    };
  };
}
