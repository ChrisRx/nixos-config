{ ... }:
# Blocky: the DNS resolver and ad blocker for the whole house, on the host so
# it does not depend on k3s. Stateless: everything is in this file.
{
  services.blocky = {
    enable = true;
    settings = {
      ports = {
        dns = 53;
        # Prometheus metrics and the API, reachable from the box and pods.
        http = 4000;
      };

      # Encrypted upstreams. Addressed by IP in bootstrapDns so Blocky needs
      # no resolver to find its resolvers.
      upstreams = {
        groups.default = [
          "https://dns.quad9.net/dns-query"
          "https://cloudflare-dns.com/dns-query"
        ];
        # Start even when no upstream answers, e.g. the box comes back from a
        # power cut before the modem does. The default refuses to start.
        init.strategy = "fast";
      };
      bootstrapDns = [
        {
          upstream = "https://dns.quad9.net/dns-query";
          ips = [
            "9.9.9.9"
            "149.112.112.112"
          ];
        }
        {
          upstream = "https://cloudflare-dns.com/dns-query";
          ips = [
            "1.1.1.1"
            "1.0.0.1"
          ];
        }
      ];

      # Local names (*.internal) and reverse lookups stay with the router, which
      # knows the DHCP clients.
      conditional.mapping = {
        "internal" = "10.100.1.1";
        "100.10.in-addr.arpa" = "10.100.1.1";
      };
      clientLookup.upstream = "10.100.1.1";

      # This machine has a fixed address and never registers with the router,
      # so its own name is answered here.
      #
      # k8s.internal and every name under it go to Traefik in k3s, so an
      # Ingress for <app>.k8s.internal needs no change here.
      customDNS.mapping = {
        "voyager.internal" = "10.100.20.10";
        "k8s.internal" = "10.100.20.50";
        # The HTTPS names. Internal only: this subdomain has no public records
        # apart from short-lived certificate challenges.
        "home.chrisrx.dev" = "10.100.20.50";
        # One name under it that is not Traefik: QuakeKube's WebTransport
        # endpoint, which browsers reach directly over UDP. The more specific
        # name wins over the one above.
        "quake-wt.home.chrisrx.dev" = "10.100.20.55";
      };

      blocking = {
        denylists.ads = [
          "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
          "https://big.oisd.nl/domainswild"
        ];
        # LG webOS firmware update servers, so the TV stops pushing upgrades.
        # snu.lge.com is the current one, su.lge.com the one older webOS used.
        denylists.lgtv = [
          ''
            snu.lge.com
            su.lge.com
          ''
        ];
        clientGroupsBlock.default = [
          "ads"
          "lgtv"
        ];
        loading = {
          # Start answering right away and block once the lists are in, so a
          # slow list download never delays DNS for the house.
          strategy = "fast";
          refreshPeriod = "24h";
        };
      };

      caching = {
        minTime = "5m";
        prefetching = true;
      };

      # One line per query in the journal: client, name, answer and why
      # (resolved, cached, blocked). `journalctl -u blocky -f` to watch.
      queryLog.type = "console";

      prometheus.enable = true;
    };
  };

  networking.firewall = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [ 53 ];
  };
}
