{ ... }:
{
  cluster.k3s = {
    enable = true;
    # Below the DHCP range (.100-.239).
    lbPool = {
      start = "10.100.20.50";
      stop = "10.100.20.79";
    };
    lbInterfaces = [ "^bond0$" ];
    # Blocky answers every name under this domain with Traefik's address,
    # and Traefik serves a wildcard certificate for it (issued by
    # cert-manager in the cluster repo).
    domain = "home.chrisrx.dev";
    tls = true;
  };
}
