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
    # Blocky answers every name under this domain with Traefik's address.
    domain = "k8s.internal";
  };
}
