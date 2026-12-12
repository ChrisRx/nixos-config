{
  config,
  lib,
  pkgs,
  ...
}:
# Offsite copy on Cloudflare R2, so the machine can be rebuilt from R2 plus
# two secrets kept offline: the age key and the R2 credential.
#
# Two nightly jobs:
#
#   git-bundles   Fetches the three repos this setup is built from and writes
#                 each as a single-file git bundle into the Garage bucket
#                 `git-bundles`.
#   r2-mirror     Copies Garage buckets and the host's own backup data to R2.
#
# Everything goes to R2 through rclone's crypt layer, so R2 only ever holds
# ciphertext. The one exception is the git bundles, which go up as they are:
# the crypt password lives in the secrets repo, and that repo has to be
# readable first in a recovery. Its secrets are sops-encrypted inside the
# bundle regardless.
#
# A sync copies deletions too. Anything it would overwrite or remove on R2 is
# moved under an archive prefix instead, and kept for 90 days.
#
# Secrets come from hosts/voyager/add-backup-secrets.sh.
let
  repos = [
    {
      name = "nixos-config";
      url = "https://github.com/ChrisRx/nixos-config.git";
      key = null;
    }
    {
      name = "home-cluster";
      url = "git@github.com:ChrisRx/home-cluster.git";
      # The same read-only deploy key Argo CD uses.
      key = config.sops.secrets."argocd/deploy_key_b64".path;
    }
    {
      name = "nixos-secrets";
      url = "git@github.com:ChrisRx/nixos-secrets.git";
      key = config.sops.secrets."backup/secrets_repo_key_b64".path;
    }
  ];

  # Garage buckets mirrored through the crypt layer.
  cryptBuckets = [ "velero" ];

  # Host directories mirrored through the crypt layer: the k3s datastore and
  # Garage metadata snapshots, and the Syncthing folders.
  hostDirs = {
    backup = "/tank/backup";
    sync = "/tank/sync";
  };

  r2Bucket = "voyager";
  archiveDays = "90d";

  env = config.sops.templates."backup.env".path;

  common = {
    after = [
      "network-online.target"
      "garage-init.service"
      "zfs-mount.service"
    ];
    wants = [ "network-online.target" ];
    # Remotes come from the environment, so there is no config file to find.
    environment.RCLONE_CONFIG = "/dev/null";
    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = env;
      StateDirectory = "voyager-backup";
      PrivateTmp = true;
    };
  };
in
{
  sops.secrets = {
    "r2/account_id" = { };
    "r2/access_key_id" = { };
    "r2/secret_access_key" = { };
    "backup/crypt_password" = { };
    "backup/garage_key_id" = { };
    "backup/garage_secret" = { };
    "backup/secrets_repo_key_b64" = { };
  };

  # rclone reads remotes from RCLONE_CONFIG_<NAME>_<OPTION>. The crypt
  # remote's password has to be in rclone's obscured form, which the mirror
  # job derives at run time from CRYPT_PASSWORD.
  sops.templates."backup.env".content = ''
    RCLONE_CONFIG_GARAGE_TYPE=s3
    RCLONE_CONFIG_GARAGE_PROVIDER=Other
    RCLONE_CONFIG_GARAGE_ENDPOINT=http://127.0.0.1:3900
    RCLONE_CONFIG_GARAGE_REGION=garage
    RCLONE_CONFIG_GARAGE_FORCE_PATH_STYLE=true
    RCLONE_CONFIG_GARAGE_ACCESS_KEY_ID=${config.sops.placeholder."backup/garage_key_id"}
    RCLONE_CONFIG_GARAGE_SECRET_ACCESS_KEY=${config.sops.placeholder."backup/garage_secret"}
    RCLONE_CONFIG_R2_TYPE=s3
    RCLONE_CONFIG_R2_PROVIDER=Cloudflare
    RCLONE_CONFIG_R2_ENDPOINT=https://${
      config.sops.placeholder."r2/account_id"
    }.r2.cloudflarestorage.com
    RCLONE_CONFIG_R2_REGION=auto
    RCLONE_CONFIG_R2_NO_CHECK_BUCKET=true
    RCLONE_CONFIG_R2_ACCESS_KEY_ID=${config.sops.placeholder."r2/access_key_id"}
    RCLONE_CONFIG_R2_SECRET_ACCESS_KEY=${config.sops.placeholder."r2/secret_access_key"}
    RCLONE_CONFIG_R2CRYPT_TYPE=crypt
    RCLONE_CONFIG_R2CRYPT_REMOTE=r2:${r2Bucket}/crypt
    RCLONE_CONFIG_R2CRYPT_FILENAME_ENCRYPTION=standard
    RCLONE_CONFIG_R2CRYPT_DIRECTORY_NAME_ENCRYPTION=true
    CRYPT_PASSWORD=${config.sops.placeholder."backup/crypt_password"}
  '';

  programs.ssh.knownHosts."github.com".publicKey =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";

  systemd.services.git-bundles = lib.recursiveUpdate common {
    description = "Bundle the config repos into Garage";
    path = [
      pkgs.git
      pkgs.openssh
      pkgs.rclone
      pkgs.coreutils
    ];
    script = ''
      set -eu
      state=/var/lib/voyager-backup/repos
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      mkdir -p "$state"
      failed=0

      bundle() {
        name=$1 url=$2 key=$3
        if [ -n "$key" ]; then
          base64 -d "$key" >"$work/$name.key"
          chmod 600 "$work/$name.key"
          export GIT_SSH_COMMAND="ssh -i $work/$name.key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes"
        else
          unset GIT_SSH_COMMAND
        fi
        if [ -d "$state/$name.git" ]; then
          git --git-dir "$state/$name.git" remote set-url origin "$url"
          git --git-dir "$state/$name.git" fetch --quiet --prune origin '+refs/*:refs/*'
        else
          git clone --quiet --mirror "$url" "$state/$name.git"
        fi
        git --git-dir "$state/$name.git" bundle create --quiet "$work/$name.bundle" --all
        git --git-dir "$state/$name.git" bundle verify --quiet "$work/$name.bundle"
        rclone copyto "$work/$name.bundle" "garage:git-bundles/$name.bundle"
        echo "bundled $name ($(du -h "$work/$name.bundle" | cut -f1))"
      }

      ${lib.concatMapStringsSep "\n" (r: ''
        bundle ${
          lib.escapeShellArgs [
            r.name
            r.url
            (if r.key == null then "" else r.key)
          ]
        } || { echo "FAILED: ${r.name}" >&2; failed=1; }
      '') repos}
      exit $failed
    '';
  };

  systemd.services.r2-mirror = lib.recursiveUpdate common {
    description = "Mirror Garage and host backups to R2";
    after = common.after ++ [ "git-bundles.service" ];
    path = [
      pkgs.rclone
      pkgs.coreutils
    ];
    script = ''
      set -eu
      export RCLONE_CONFIG_R2CRYPT_PASSWORD=$(rclone obscure "$CRYPT_PASSWORD")
      unset CRYPT_PASSWORD
      today=$(date +%F)
      flags="--fast-list --transfers 8 --stats-one-line --stats 0 -v"
      failed=0

      # The repos, readable without the crypt password.
      rclone sync $flags garage:git-bundles r2:${r2Bucket}/git-bundles \
        --backup-dir "r2:${r2Bucket}/git-archive/$today" || failed=1

      ${lib.concatMapStringsSep "\n" (b: ''
        rclone sync $flags garage:${b} r2crypt:garage/${b} \
          --backup-dir "r2crypt:archive/$today/garage/${b}" || failed=1
      '') cryptBuckets}

      ${lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: dir: ''
          if [ -d ${dir} ]; then
            rclone sync $flags ${dir} r2crypt:host/${name} \
              --backup-dir "r2crypt:archive/$today/host/${name}" || failed=1
          fi
        '') hostDirs
      )}

      # Drop archived copies past their retention.
      rclone delete --min-age ${archiveDays} --rmdirs r2crypt:archive || true
      rclone delete --min-age ${archiveDays} --rmdirs r2:${r2Bucket}/git-archive || true

      exit $failed
    '';
  };

  systemd.timers.git-bundles = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "04:10";
      Persistent = true;
    };
  };
  systemd.timers.r2-mirror = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "04:40";
      Persistent = true;
    };
  };
}
