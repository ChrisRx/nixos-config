{ config, lib, ... }:
# Tailscale: how the laptop and phone reach this machine from anywhere, and
# through it a few addresses on the server network.
#
# First login uses an auth key from the secrets file
# (hosts/voyager/set-secret.sh tailscale/auth_key). After that the node's
# identity lives in /var/lib/tailscale and the key is not used again, unless
# the machine is reinstalled.
#
# Two things to do once in the Tailscale admin console after it joins:
# disable key expiry for this machine, and approve the advertised routes.
let
  cfg = config.services.tailscale;

  # Addresses on the server network offered to the tailnet. Deliberately not
  # the whole subnet: this machine is left out, so a laptop at home that
  # accepts these routes still reaches it (and its DNS) directly over the LAN
  # instead of through the tunnel. Use its tailnet name to reach it remotely.
  routes = [
    # The Cilium LoadBalancer pool, .50 to .79, as the smallest covering
    # blocks (.48 to .79).
    "10.100.20.48/28"
    "10.100.20.64/28"
    # The router's address on this network, for its admin interface.
    "10.100.20.1/32"
  ];
in
{
  services.tailscale = {
    enable = true;
    authKeyFile = config.sops.secrets."tailscale/auth_key".path;
    # Forwarding sysctls for a subnet router.
    useRoutingFeatures = "server";
    # A direct path through the router when it will map one, instead of a
    # relay.
    openFirewall = true;
    # Applied on every start, so the routes follow this file.
    extraSetFlags = [
      "--advertise-routes=${lib.concatStringsSep "," routes}"
      # This machine keeps its own resolver settings. The tailnet's DNS is
      # meant to point at the Blocky running here.
      "--accept-dns=false"
    ];
  };

  sops.secrets."tailscale/auth_key" = lib.mkIf cfg.enable { };

  # The tailnet is only the user's own devices: everything this host serves
  # is reachable from it.
  networking.firewall.trustedInterfaces = [ "tailscale0" ];
}
