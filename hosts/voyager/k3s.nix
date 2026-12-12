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

    # Single sign-on through Authelia (cluster repo, workloads/authelia; its
    # secrets are in ./auth.nix). Hubble has no login of its own, so Traefik
    # checks with Authelia before letting a request through. Argo CD logs
    # users in through it and keeps its local admin as a fallback.
    hubbleIngressAnnotations = {
      "traefik.ingress.kubernetes.io/router.middlewares" = "authelia-forwardauth@kubernetescrd";
    };
    # Headlamp acts on the cluster as whoever signed in, so the API server
    # itself has to accept Authelia's tokens.
    oidc = {
      issuer = "https://auth.home.chrisrx.dev";
      clientID = "headlamp";
      adminGroup = "admins";
    };
    argocd.oidc = {
      name = "Authelia";
      issuer = "https://auth.home.chrisrx.dev";
      clientID = "argocd";
      clientSecret = "$argocd-oidc:clientSecret";
      adminGroup = "admins";
    };
  };
}
