{ ... }:
# Unlocking the LUKS root after a reboot or power cut. Two paths:
#
#   1. Console passphrase prompt (keyboard or an IP KVM).
#   2. SSH into the initrd: `ssh -p 2222 root@10.100.20.10`, then
#      `systemctl default` asks for the passphrase and continues the boot.
#
# The pool's key file sits on the root filesystem, so this one passphrase
# unlocks everything.
{
  # systemd in the initrd: what both networking and a later TPM2 enrollment
  # build on.
  boot.initrd.systemd.enable = true;

  boot.initrd.availableKernelModules = [
    # USB keyboard and the KVM's emulated keyboard at the prompt.
    "xhci_pci"
    "usbhid"
    "hid_generic"
    # The RTL8127 10GbE ports and the bond, for SSH unlock.
    "r8169"
    "bonding"
  ];

  boot.initrd.network.ssh = {
    enable = true;
    # Not 22: the initrd has its own host key, and sharing the port would make
    # every client complain about a changed key.
    port = 2222;
    authorizedKeyFiles = [ ./authorized_keys ];
    # Read from the target's disk when the bootloader is installed, not from
    # the nix store. bootstrap-secrets.sh generates it and nixos-anywhere
    # delivers it with --extra-files.
    hostKeys = [ "/etc/secrets/initrd/ssh_host_ed25519_key" ];
  };
}
