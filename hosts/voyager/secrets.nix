{ config, ... }:
# sops-nix. The encrypted file is NOT in this (public) repo and not in the nix
# store. It lives in the private nixos-secrets repo and is copied onto the
# machine as a plain file: by install.sh at install time and by deploy.sh on
# every deploy. It is not a flake input, so the flake never fetches it.
#
# It is encrypted to two age recipients: your personal key, and this host's
# SSH host key, which bootstrap-secrets.sh generates before the install so the
# host can decrypt on its very first boot.
#
# The file also holds zfs/tank_key. Nothing reads it at boot (the pool uses
# /etc/zfs/keys/tank.key); it is the archived copy that makes the pool
# recoverable from the age key alone if the NVMe dies.
{
  sops = {
    defaultSopsFile = "/var/lib/sops/voyager.yaml";
    # The file is read on the machine at activation, so there is nothing to
    # check at build time. A misspelt secret name fails on activation instead.
    validateSopsFiles = false;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

    # Console and sudo password for root and the user, as a hash. SSH stays
    # key-only; this is for the keyboard when the network is down. Set it with
    # hosts/voyager/set-console-password.sh.
    secrets."users/password_hash".neededForUsers = true;

    secrets."garage/rpc_secret" = { };
    secrets."garage/admin_token" = { };

    templates."garage.env".content = ''
      GARAGE_RPC_SECRET=${config.sops.placeholder."garage/rpc_secret"}
      GARAGE_ADMIN_TOKEN=${config.sops.placeholder."garage/admin_token"}
    '';
  };

  # Several secrets reach the cluster as manifests: a sops template whose
  # path is a link in k3s's manifests directory. k3s decides whether to
  # re-apply a manifest from the link's own timestamp, which does not change
  # when the secret behind it does. Refreshing the links on every activation
  # makes a changed secret take effect on deploy. Re-applying an unchanged
  # one does nothing.
  system.activationScripts.refreshSecretManifests = {
    deps = [ "setupSecrets" ];
    text = ''
      for link in /var/lib/rancher/k3s/server/manifests/*.yaml; do
        [ -L "$link" ] || continue
        case "$(readlink "$link")" in
          /run/secrets/*) touch -h "$link" ;;
        esac
      done
    '';
  };
}
