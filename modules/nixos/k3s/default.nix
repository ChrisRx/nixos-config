{ config, lib, ... }:
# Single-node k3s with Cilium as the CNI, kube-proxy replacement and
# LoadBalancer IPAM. Same design as hosts/cube/k3s.nix, with the per-host
# values lifted into options.
#
# k3s's own flannel, network policy controller, kube-proxy and ServiceLB are
# turned off and Cilium takes over all four. Traefik stays as the ingress
# controller, and its LoadBalancer Service gets an IP from Cilium's pool.
let
  cfg = config.cluster.k3s;

  # Makes Traefik route an Ingress on its HTTPS entry point only, with its
  # default certificate.
  tlsAnnotations = lib.optionalAttrs cfg.tls {
    "traefik.ingress.kubernetes.io/router.entrypoints" = "websecure";
    "traefik.ingress.kubernetes.io/router.tls" = "true";
  };

  # Pod annotations that the monitoring stack's annotation-based scrape job
  # looks for.
  scrape = port: {
    "prometheus.io/scrape" = "true";
    "prometheus.io/port" = toString port;
  };
in
{
  options.cluster.k3s = {
    enable = lib.mkEnableOption "single-node k3s with Cilium";

    lbPool = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            start = lib.mkOption { type = lib.types.str; };
            stop = lib.mkOption { type = lib.types.str; };
          };
        }
      );
      default = null;
      description = ''
        Address range Cilium hands to LoadBalancer Services and answers ARP
        for. It has to be inside the node's own subnet and outside the DHCP
        range. Null leaves the pool undeployed.
      '';
    };

    lbInterfaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "^en.*" ];
      description = "Interface regexes the LoadBalancer addresses are announced on.";
    };

    domain = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "k8s.internal";
      description = ''
        DNS domain whose names all resolve to the ingress controller. When
        set, the bootstrap components that have a web interface get an
        Ingress under it: hubble.<domain> and argocd.<domain>.
      '';
    };

    tls = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Serve the bootstrap components' Ingresses over HTTPS only. The
        ingress controller needs a default certificate that covers the
        domain (a wildcard), which this module does not create.
      '';
    };

    hubbleIngressAnnotations = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = ''
        Extra annotations for the Hubble UI's Ingress. Hubble has no login of
        its own, so this is where an authentication middleware goes.
      '';
    };

    argocd = {
      enable = lib.mkEnableOption ''
        Argo CD and a root Application that syncs the cluster repo. NixOS owns
        only this bootstrap layer (Cilium, the LoadBalancer pool, Argo CD);
        everything else in the cluster comes from the repo
      '';
      repoURL = lib.mkOption {
        type = lib.types.str;
        example = "git@github.com:example/home-cluster.git";
        description = "Git URL of the cluster repo, in SSH form for a private repo.";
      };
      revision = lib.mkOption {
        type = lib.types.str;
        default = "main";
      };
      path = lib.mkOption {
        type = lib.types.str;
        default = "apps";
        description = "Directory of Application manifests the root Application syncs.";
      };
      oidc = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.submodule {
            options = {
              name = lib.mkOption {
                type = lib.types.str;
                description = "Label on the login button.";
              };
              issuer = lib.mkOption { type = lib.types.str; };
              clientID = lib.mkOption { type = lib.types.str; };
              clientSecret = lib.mkOption {
                type = lib.types.str;
                example = "$argocd-oidc:clientSecret";
                description = ''
                  A reference to a key in a Secret in the argocd namespace,
                  as $<secret>:<key>. The Secret needs the label
                  app.kubernetes.io/part-of=argocd.
                '';
              };
              adminGroup = lib.mkOption {
                type = lib.types.str;
                description = "Members of this group get Argo CD's admin role.";
              };
            };
          }
        );
        default = null;
        description = ''
          Single sign-on through an OIDC provider. The local admin login keeps
          working beside it.
        '';
      };
      address = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Fixed LoadBalancer address for the Argo CD UI, from lbPool.";
      };
    };
    oidc = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            issuer = lib.mkOption { type = lib.types.str; };
            clientID = lib.mkOption {
              type = lib.types.str;
              description = "The client the tokens must have been issued to.";
            };
            usernameClaim = lib.mkOption {
              type = lib.types.str;
              default = "preferred_username";
            };
            groupsClaim = lib.mkOption {
              type = lib.types.str;
              default = "groups";
            };
            adminGroup = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Members of this group get cluster-admin.";
            };
          };
        }
      );
      default = null;
      description = ''
        Let the API server accept tokens from an OIDC provider, for web
        interfaces that act on the cluster as the signed-in user. Users and
        groups from it are prefixed with "oidc:". The issuer has to be
        reachable from this machine by name.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.k3s.autoDeployCharts.argocd = lib.mkIf cfg.argocd.enable {
      repo = "https://argoproj.github.io/argo-helm";
      name = "argo-cd";
      version = "10.20.4";
      hash = "sha256-5L/5fLJEgf3GpVtbmpziPfTnewLk2DGcO9nBfXgDhwc=";
      targetNamespace = "argocd";
      createNamespace = true;
      # recursiveUpdate, not //: both halves set keys under `server`.
      values =
        lib.recursiveUpdate
          {
            # One user, no SSO, nothing to notify.
            dex.enabled = false;
            notifications.enabled = false;
            # Metrics, found by Prometheus through the pod annotations (no
            # ServiceMonitor, so this does not depend on the monitoring CRDs).
            controller.podAnnotations = scrape 8082;
            server.podAnnotations = scrape 8083;
            repoServer.podAnnotations = scrape 8084;
            controller.metrics.enabled = true;
            server.metrics.enabled = true;
            repoServer.metrics.enabled = true;
            # Let an Application report the health of the Applications it creates.
            # Without this the root app counts a child as healthy the moment it
            # exists, and sync waves between apps order nothing.
            configs.cm."resource.customizations.health.argoproj.io_Application" = ''
              hs = {}
              hs.status = "Progressing"
              hs.message = ""
              if obj.status ~= nil and obj.status.health ~= nil then
                hs.status = obj.status.health.status
                if obj.status.health.message ~= nil then
                  hs.message = obj.status.health.message
                end
              end
              return hs
            '';
            server.service = {
              type = "LoadBalancer";
              annotations = lib.optionalAttrs (cfg.argocd.address != null) {
                "lbipam.cilium.io/ips" = cfg.argocd.address;
              };
            };
          }
          (
            # Deep merges throughout: the pieces share top-level keys such as
            # `configs` and `server`.
            lib.recursiveUpdate
              (lib.optionalAttrs (cfg.domain != null) {
                # Argo CD itself speaks plain HTTP; the ingress controller in front of
                # it does TLS when cfg.tls is set. The LoadBalancer address answers
                # over http either way.
                global.domain = "argocd.${cfg.domain}";
                configs.params."server.insecure" = true;
                server.ingress = {
                  enabled = true;
                  ingressClassName = "traefik";
                  hostname = "argocd.${cfg.domain}";
                  annotations = tlsAnnotations;
                };
              })
              (
                lib.optionalAttrs (cfg.argocd.oidc != null) {
                  configs.cm."oidc.config" = ''
                    name: ${cfg.argocd.oidc.name}
                    issuer: ${cfg.argocd.oidc.issuer}
                    clientID: ${cfg.argocd.oidc.clientID}
                    clientSecret: ${cfg.argocd.oidc.clientSecret}
                    requestedScopes: [openid, profile, email, groups]
                  '';
                  configs.rbac = {
                    scopes = "[groups]";
                    "policy.csv" = "g, ${cfg.argocd.oidc.adminGroup}, role:admin\n";
                  };
                }
              )
          );
    };

    # The app of apps. Everything under `path` in the repo is an Application,
    # and this keeps them in sync, including removing ones deleted from git.
    services.k3s.manifests.argocd-root = {
      enable = cfg.argocd.enable;
      content = lib.optionals cfg.argocd.enable [
        {
          apiVersion = "argoproj.io/v1alpha1";
          kind = "Application";
          metadata = {
            name = "root";
            namespace = "argocd";
          };
          spec = {
            project = "default";
            source = {
              repoURL = cfg.argocd.repoURL;
              targetRevision = cfg.argocd.revision;
              path = cfg.argocd.path;
            };
            destination = {
              server = "https://kubernetes.default.svc";
              namespace = "argocd";
            };
            syncPolicy.automated = {
              prune = true;
              selfHeal = true;
            };
          };
        }
      ];
    };

    services.k3s = {
      enable = true;
      role = "server";
      disable = [ "servicelb" ];
      extraFlags = [
        "--flannel-backend=none"
        "--disable-network-policy"
        "--disable-kube-proxy"
        # Readable by the wheel group, for kubectl on the box without sudo.
        "--write-kubeconfig-mode=0640"
        "--write-kubeconfig-group=wheel"
      ]
      ++ lib.optionals (cfg.oidc != null) [
        "--kube-apiserver-arg=oidc-issuer-url=${cfg.oidc.issuer}"
        "--kube-apiserver-arg=oidc-client-id=${cfg.oidc.clientID}"
        "--kube-apiserver-arg=oidc-username-claim=${cfg.oidc.usernameClaim}"
        "--kube-apiserver-arg=oidc-username-prefix=oidc:"
        "--kube-apiserver-arg=oidc-groups-claim=${cfg.oidc.groupsClaim}"
        "--kube-apiserver-arg=oidc-groups-prefix=oidc:"
      ];

      manifests.oidc-admins =
        let
          on = cfg.oidc != null && cfg.oidc.adminGroup != null;
        in
        {
          enable = on;
          content = lib.optionals on [
            {
              apiVersion = "rbac.authorization.k8s.io/v1";
              kind = "ClusterRoleBinding";
              metadata.name = "oidc-admins";
              roleRef = {
                apiGroup = "rbac.authorization.k8s.io";
                kind = "ClusterRole";
                name = "cluster-admin";
              };
              subjects = [
                {
                  apiGroup = "rbac.authorization.k8s.io";
                  kind = "Group";
                  name = "oidc:${cfg.oidc.adminGroup}";
                }
              ];
            }
          ];
        };

      autoDeployCharts.cilium = {
        repo = "https://helm.cilium.io";
        name = "cilium";
        version = "1.20.5";
        hash = "sha256-DHWS63UXns9G3T7CIUWRbwFkxEASFOoVr7WyMLHRGiE=";
        targetNamespace = "kube-system";
        # The node stays NotReady, and tainted, until a CNI runs, so the job
        # installing the CNI has to tolerate that. Bootstrap mode runs it on
        # the host network with the tolerations it needs.
        extraFieldDefinitions.spec.bootstrap = true;
        values = {
          # With kube-proxy gone, Cilium cannot reach the API server through
          # the kubernetes Service, so it is pointed at it directly.
          k8sServiceHost = "127.0.0.1";
          k8sServicePort = 6443;
          kubeProxyReplacement = true;

          # Pod addresses come from the node's podCIDR, which k3s assigns out
          # of its 10.42.0.0/16 cluster CIDR. Cilium's own default pool is
          # 10.0.0.0/8 and collides with the 10.100.x LAN.
          ipam.mode = "kubernetes";

          # cni.binPath and cni.confPath stay at Cilium's defaults. With
          # --flannel-backend=none, containerd uses the standard paths.

          operator.replicas = 1;

          # Answer ARP for LoadBalancer IPs on the LAN. L2 announcements use
          # leases, so the client rate limit is raised as the Cilium docs
          # recommend.
          l2announcements.enabled = true;
          k8sClientRateLimit = {
            qps = 10;
            burst = 20;
          };

          # Hubble: flow visibility, with a web interface that maps traffic
          # between pods.
          hubble = {
            relay.enabled = true;
            ui = {
              enabled = true;
              ingress = lib.optionalAttrs (cfg.domain != null) {
                enabled = true;
                className = "traefik";
                hosts = [ "hubble.${cfg.domain}" ];
                annotations = tlsAnnotations // cfg.hubbleIngressAnnotations;
              };
            };
            metrics.enabled = [
              "dns"
              "drop"
              "tcp"
              "flow"
              "icmp"
              "http"
            ];
          };
          # Metrics from the agent and the operator. Exposed with pod
          # annotations, not ServiceMonitors: the CNI has to install on a
          # cluster that has no monitoring CRDs yet.
          prometheus.enabled = true;
          operator.prometheus.enabled = true;
        };
      };

      # Check the apiVersions against the running cluster with
      # `kubectl api-resources | grep -i cilium`: these CRDs have moved
      # between v2alpha1 and v2 across Cilium releases.
      manifests.cilium-lb = {
        enable = cfg.lbPool != null;
        content = lib.optionals (cfg.lbPool != null) [
          {
            apiVersion = "cilium.io/v2";
            kind = "CiliumLoadBalancerIPPool";
            metadata.name = "lan";
            spec.blocks = [ { inherit (cfg.lbPool) start stop; } ];
          }
          {
            apiVersion = "cilium.io/v2alpha1";
            kind = "CiliumL2AnnouncementPolicy";
            metadata.name = "lan";
            spec = {
              loadBalancerIPs = true;
              interfaces = cfg.lbInterfaces;
            };
          }
        ];
      };
    };

    # kubectl, helm, cilium and k9s on the box find the cluster without flags.
    environment.variables.KUBECONFIG = "/etc/rancher/k3s/k3s.yaml";

    networking.firewall = {
      # Kubernetes API, for kubectl from the LAN.
      allowedTCPPorts = [ 6443 ];
      # Pod and Cilium datapath traffic.
      trustedInterfaces = [
        "cilium_host"
        "cilium_net"
        "cilium_vxlan"
        "lxc+"
      ];
      # The strict reverse path filter drops Cilium's asymmetric routes.
      checkReversePath = "loose";
    };
  };
}
