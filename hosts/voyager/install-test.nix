{ lib, pkgs, ... }:
# The `voyager-test` flake output: `voyager-install` with throwaway keys,
# for disko's VM install test. Never install a real machine from it.
#
#   nix build -L .#nixosConfigurations.voyager-test.config.system.build.installTest
#
# The test partitions six virtual disks with the real layout (LUKS root plus
# the five-disk raidz1 pool), installs this configuration, reboots into it,
# types the passphrase at the console and checks the host services.
#
# Differences from the real machine:
#   - keys are throwaway ones generated during the build
#   - the pool key is a passphrase file instead of a hex key
#   - k3s, Tailscale and earlyoom are off: the test VM has 1GiB of RAM and
#     no network
let
  testKeys =
    pkgs.runCommand "voyager-test-keys"
      {
        nativeBuildInputs = [
          pkgs.age
          pkgs.sops
          pkgs.openssh
          pkgs.mkpasswd
        ];
      }
      ''
        mkdir -p $out
        age-keygen -o $out/age.txt
        ssh-keygen -q -t ed25519 -N "" -f $out/initrd_host_key
        cat > $out/secrets.yaml <<YAML
        garage:
          rpc_secret: "0000000000000000000000000000000000000000000000000000000000000000"
          admin_token: test-admin-token
        users:
          password_hash: "$(mkpasswd -m yescrypt test)"
        argocd:
          deploy_key_b64: "dGVzdA=="
        r2:
          account_id: "test"
          access_key_id: "test"
          secret_access_key: "test"
        cloudflare:
          api_token: "test"
        authelia:
          jwt_secret: "test"
          session_secret: "test"
          storage_encryption_key: "test"
          oidc_hmac_secret: "test"
          oidc_issuer_key_b64: "dGVzdA=="
          users_database_b64: "dGVzdA=="
          oidc_grafana_secret: "test"
          oidc_grafana_digest: "test"
          oidc_argocd_secret: "test"
          oidc_argocd_digest: "test"
        grafana:
          admin_password: "test"
        ntfy:
          url: "https://ntfy.invalid/test"
        backup:
          crypt_password: "test"
          garage_key_id: "GK0123456789abcdef01234567"
          garage_secret: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
          secrets_repo_key_b64: "dGVzdA=="
        YAML
        sops --encrypt --age "$(age-keygen -y $out/age.txt)" --in-place $out/secrets.yaml
      '';
in
{
  disko.tests = {
    bootCommands = ''
      machine.wait_for_console_text("assphrase for")
      machine.send_console("secretsecret\n")
    '';

    extraChecks = ''
      machine.wait_for_unit("multi-user.target")
      machine.succeed("getent shadow root | cut -d: -f2 | grep -q '^\$y\$'")
      machine.succeed("getent shadow chris | cut -d: -f2 | grep -q '^\$y\$'")
      machine.succeed("zpool status tank | grep -q raidz1")
      machine.succeed("test $(zpool status tank | grep -c 'vd.*ONLINE') -eq 5")
      machine.succeed("zfs get -H -o value keystatus tank | grep -qx available")
      machine.succeed("mountpoint /tank/garage && mountpoint /tank/backup && mountpoint /tank/sync")
      machine.wait_for_unit("syncthing.service")
      machine.succeed("findmnt -no FSTYPE / | grep -qx ext4")
      machine.succeed("cryptsetup status cryptroot | grep -q 'is active'")
      machine.wait_for_unit("blocky.service")
      machine.wait_for_open_port(53)
      machine.wait_for_unit("garage.service")
      machine.wait_for_unit("garage-init.service")
      machine.succeed("garage bucket list | grep -q velero")
      machine.succeed("garage bucket list | grep -q git-bundles")
      # Via a file: garage aborts if grep closes the pipe before it is done.
      machine.succeed("garage key info GK0123456789abcdef01234567 >/tmp/key && grep -q backup /tmp/key")
      machine.succeed("systemctl list-timers --all | grep -q r2-mirror")
      machine.wait_for_unit("prometheus-node-exporter.service")
      machine.wait_for_open_port(9100)
      # Via files: curl fails if grep closes the pipe before it is done.
      machine.succeed("curl -sf -o /tmp/node http://127.0.0.1:9100/metrics && grep -q node_systemd_unit_state /tmp/node")
      machine.succeed("curl -sf -o /tmp/zfs http://127.0.0.1:9134/metrics && grep -q zfs_pool_health /tmp/zfs")
      machine.succeed("test -d /tank/garage/data")
      machine.succeed("systemctl start k3s-db-backup.service")
      print(machine.succeed("zfs list; garage status; systemctl --failed"))
    '';

  };

  sops.defaultSopsFile = lib.mkForce "${testKeys}/secrets.yaml";
  sops.age.sshKeyPaths = lib.mkForce [ ];
  # sops-nix refuses a key file in the store, so it is copied out before
  # the secrets are installed.
  sops.age.keyFile = "/run/test-age.txt";
  system.activationScripts.testAgeKey.text = ''
    install -m 0600 ${testKeys}/age.txt /run/test-age.txt
  '';
  system.activationScripts.setupSecrets.deps = [ "testAgeKey" ];
  system.activationScripts.setupSecretsForUsers.deps = [ "testAgeKey" ];
  # The option takes plain path strings read at bootloader install, so
  # the store reference is dropped and the keys kept alive separately.
  boot.initrd.network.ssh.hostKeys = lib.mkForce [
    (builtins.unsafeDiscardStringContext "${testKeys}/initrd_host_key")
  ];
  system.extraDependencies = [ testKeys ];

  # The harness puts its dummy key at /tmp/secret.key in the installer.
  disko.devices.disk.system.content.partitions.luks.content.passwordFile =
    lib.mkForce "/tmp/secret.key";
  disko.devices.zpool.tank.rootFsOptions = {
    keyformat = lib.mkForce "passphrase";
    keylocation = lib.mkForce "file:///tmp/secret.key";
  };
  # ...and the booted system needs the same file before the pool import.
  systemd.services.test-pool-key = {
    wantedBy = [ "zfs-import-tank.service" ];
    before = [ "zfs-import-tank.service" ];
    unitConfig.DefaultDependencies = false;
    serviceConfig.Type = "oneshot";
    script = "echo -n secretsecret > /tmp/secret.key";
  };

  services.k3s.enable = lib.mkForce false;
  # Its threshold is a share of total memory, and the test VM has 1GiB.
  services.earlyoom.enable = lib.mkForce false;
  # Needs a real auth key and the internet.
  services.tailscale.enable = lib.mkForce false;
}
