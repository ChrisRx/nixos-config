{ ... }:
# Static address on the server network (10.100.20.0/24, DHCP hands out
# .100-.239). A DNS server must not depend on a DHCP lease.
#
# Both 10GbE ports go into an active-backup bond, so the address follows
# whichever port has a cable and the config does not depend on NIC names.
# The same definitions are used inside the initrd for SSH unlock (unlock.nix).
let
  address = "10.100.20.10";
  gateway = "10.100.20.1";

  netdevs."10-bond0" = {
    netdevConfig = {
      Name = "bond0";
      Kind = "bond";
    };
    bondConfig = {
      Mode = "active-backup";
      MIIMonitorSec = "100ms";
    };
  };

  networks = {
    # en* matches the physical ports only. Cilium's veth and lxc interfaces
    # have other names and stay unmanaged.
    "10-bond0-ports" = {
      matchConfig.Name = "en*";
      networkConfig.Bond = "bond0";
    };
    "20-bond0" = {
      matchConfig.Name = "bond0";
      address = [ "${address}/24" ];
      routes = [ { Gateway = gateway; } ];
      # The host resolves through the gateway, never through its own Blocky.
      # That keeps the box able to resolve (and k3s able to pull images) while
      # Blocky is down, and keeps CoreDNS, which inherits this resolv.conf,
      # from forwarding into a loop.
      dns = [ gateway ];
      # IPv6 by router advertisement, with a fixed host part: whatever prefix
      # the network announces, this machine is <prefix>::10. That gives Blocky
      # an IPv6 address stable enough to hand out as a DNS server.
      networkConfig.IPv6AcceptRA = true;
      ipv6AcceptRAConfig = {
        Token = "static:::10";
        UseDNS = false;
      };
      linkConfig.RequiredForOnline = "routable";
    };
  };
in
{
  networking.useNetworkd = true;
  networking.useDHCP = false;
  # No stub resolver: Blocky owns port 53 on every address.
  services.resolved.enable = false;
  networking.nameservers = [ gateway ];

  systemd.network = {
    enable = true;
    inherit netdevs networks;
  };

  boot.initrd.systemd.network = {
    enable = true;
    inherit netdevs networks;
  };
}
