{ ... }:
# k3s with Cilium as the CNI, kube-proxy replacement and LoadBalancer IPAM.
#
# k3s's own flannel, network policy controller, kube-proxy and ServiceLB are
# turned off and Cilium takes over all four. Traefik stays: it is the ingress
# controller, and its LoadBalancer Service gets an IP from Cilium's pool.
{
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
    ];

    autoDeployCharts.cilium = {
      repo = "https://helm.cilium.io";
      name = "cilium";
      version = "1.20.5";
      hash = "sha256-DHWS63UXns9G3T7CIUWRbwFkxEASFOoVr7WyMLHRGiE=";
      targetNamespace = "kube-system";
      # The node stays NotReady, and tainted, until a CNI runs, so the job
      # installing the CNI has to tolerate that. Bootstrap mode runs it on the
      # host network with the tolerations it needs.
      extraFieldDefinitions.spec.bootstrap = true;
      values = {
        # With kube-proxy gone, Cilium cannot reach the API server through the
        # kubernetes Service, so it is pointed at it directly. The server
        # listens on every interface, so localhost keeps working when DHCP
        # hands the box a new address.
        k8sServiceHost = "127.0.0.1";
        k8sServicePort = 6443;
        kubeProxyReplacement = true;

        # Pod addresses come from the node's podCIDR, which k3s assigns out of
        # its 10.42.0.0/16 cluster CIDR. Cilium's own default pool is
        # 10.0.0.0/8 and can collide with a 10.x LAN.
        ipam.mode = "kubernetes";

        # cni.binPath and cni.confPath stay at Cilium's defaults, /opt/cni/bin
        # and /etc/cni/net.d. k3s points containerd at its own CNI directories
        # only while flannel is on. With --flannel-backend=none, containerd
        # falls back to the standard paths (check with `k3s crictl info`).

        operator.replicas = 1;

        # Answer ARP for LoadBalancer IPs on the LAN, which is what MetalLB's
        # L2 mode did. L2 announcements use leases, so the client rate limit
        # is raised as the Cilium docs recommend.
        l2announcements.enabled = true;
        k8sClientRateLimit = {
          qps = 10;
          burst = 20;
        };
      };
    };

    # The LoadBalancer address pool and the policy that announces it.
    # Disabled until you pick a range on your LAN that DHCP does not hand out.
    #
    # Check the apiVersions against the running cluster first with
    # `kubectl api-resources | grep -i cilium`: these CRDs have moved between
    # v2alpha1 and v2 across Cilium releases.
    manifests.cilium-lb = {
      enable = false;
      content = [
        {
          apiVersion = "cilium.io/v2";
          kind = "CiliumLoadBalancerIPPool";
          metadata.name = "lan";
          spec.blocks = [
            {
              start = "192.168.1.240";
              stop = "192.168.1.250";
            }
          ];
        }
        {
          apiVersion = "cilium.io/v2alpha1";
          kind = "CiliumL2AnnouncementPolicy";
          metadata.name = "lan";
          spec = {
            loadBalancerIPs = true;
            # Only announce on the wired NICs (en* covers both ports).
            interfaces = [ "^en.*" ];
          };
        }
      ];
    };
  };

  networking.firewall = {
    # Kubernetes API, for kubectl from the LAN. LoadBalancer IPs are handled
    # by Cilium's eBPF datapath; if one turns out unreachable from the LAN,
    # the NixOS firewall is the first thing to check.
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
}
