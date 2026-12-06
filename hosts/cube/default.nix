{
  inputs,
  pkgs,
  username,
  ...
}:
# Single-node k3s server on an ASRock 4X4 BOX-4800U.
#
# Deliberately does not import modules/nixos/core: that pulls in the desktop,
# home-manager with hyprland, pipewire, and system.autoUpgrade with
# allowReboot. An unattended reboot on this host would sit at the LUKS
# passphrase prompt until someone types it in.
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.nixos-hardware.nixosModules.common-cpu-amd
    inputs.nixos-hardware.nixosModules.common-pc-ssd
    ./hardware-configuration.nix
    ./disko.nix
    ./k3s.nix
  ];

  networking.hostName = "cube";

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  # systemd in the initrd. Unlocking with the console prompt works either way,
  # but this is what TPM2 or Tang/Clevis unlocking builds on later.
  boot.initrd.systemd.enable = true;
  # USB keyboard and the KVM's emulated keyboard at the passphrase prompt.
  boot.initrd.availableKernelModules = [
    "xhci_pci"
    "usbhid"
    "hid_generic"
  ];

  # DHCP on the wired ports through systemd-networkd. The default ethernet
  # match skips virtual links, so Cilium's veth and lxc interfaces stay
  # unmanaged.
  networking.useNetworkd = true;
  networking.useDHCP = true;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      # nixos-rebuild --target-host root@cube deploys over this.
      PermitRootLogin = "prohibit-password";
    };
  };

  # One public key per line. The file is not created for you: copy your
  # public key in before installing, or login over SSH is impossible.
  users.users.root.openssh.authorizedKeys.keyFiles = [ ./authorized_keys ];
  users.users.${username} = {
    isNormalUser = true;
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
