{
  config,
  inputs,
  pkgs,
  username,
  ...
}:
# Minisforum N5 Max (Ryzen AI Max+ 395, 128GB): the house server.
#
# Host services: Blocky (DNS) and Garage (S3). They live outside k3s so DNS
# and the backup target survive a broken or rebuilt cluster.
# Cluster: single-node k3s with Cilium. NixOS installs only the bootstrap
# layer; everything else is meant to be owned by Argo CD.
#
# Like cube, this does not import modules/nixos/core (desktop, home-manager,
# autoUpgrade with reboots).
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.sops-nix.nixosModules.sops
    inputs.nixos-hardware.nixosModules.common-cpu-amd
    inputs.nixos-hardware.nixosModules.common-cpu-amd-pstate
    inputs.nixos-hardware.nixosModules.common-pc-ssd
    ../../modules/nixos/k3s
    ./hardware-configuration.nix
    ./disks.nix
    ./disko-system.nix
    ./network.nix
    ./unlock.nix
    ./zfs.nix
    ./secrets.nix
    ./blocky.nix
    ./garage.nix
    ./gpu.nix
    ./k3s.nix
    ./argocd.nix
    ./tailscale.nix
    ./syncthing.nix
    ./backup.nix
    ./monitoring.nix
    ./tls.nix
    ./auth.nix
  ];

  networking.hostName = "voyager";

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;
  # Memtest86+ in the boot menu. The memory is soldered and not ECC, so a
  # retest has to be one reboot away.
  boot.loader.systemd-boot.memtest86.enable = true;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      # nixos-rebuild --target-host root@voyager deploys over this.
      PermitRootLogin = "prohibit-password";
    };
  };

  # Users and passwords come from this config on every activation. With
  # mutable users a password file is only read when the account is first
  # created, which happens inside the installer, before secrets can be
  # decrypted: the accounts would stay locked at the console.
  users.mutableUsers = false;
  users.users.root = {
    openssh.authorizedKeys.keyFiles = [ ./authorized_keys ];
    hashedPasswordFile = config.sops.secrets."users/password_hash".path;
  };
  users.users.${username} = {
    isNormalUser = true;
    hashedPasswordFile = config.sops.secrets."users/password_hash".path;
    extraGroups = [ "wheel" ];
    shell = pkgs.zsh;
    openssh.authorizedKeys.keyFiles = [ ./authorized_keys ];
  };
  programs.zsh.enable = true;

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      username
    ];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  environment.systemPackages = with pkgs; [
    git
    vim
    htop
    curl
    dnsutils
    kubectl
    kubernetes-helm
    cilium-cli
    k9s
    smartmontools
    lm_sensors
    nvme-cli
    pciutils
    usbutils
    # Memory tests under a running system: stressapptest for RAM, and
    # memtest_vulkan for the same memory as the GPU reaches it.
    stressapptest
    memtest_vulkan
  ];

  services.fwupd.enable = true;
  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";

  # Headless box: never sleep.
  systemd.targets = {
    sleep.enable = false;
    suspend.enable = false;
    hibernate.enable = false;
    hybrid-sleep.enable = false;
  };

  system.stateVersion = "26.05";
}
