# voyager

A NAS and single-node Kubernetes host: NVMe system drive (LUKS, ext4), a
five-disk encrypted raidz1 pool, Blocky and Garage as host services, and k3s
with Cilium from `modules/nixos/k3s`.

| Flake output | Use |
|---|---|
| `voyager` | Daily use, and reinstalling onto a new system drive. Formats the system drive only and imports the existing pool. |
| `voyager-install` | First install only. Destructive: also creates the pool. |
| `voyager-test` | VM install test with throwaway keys. |

```
nix build -L .#nixosConfigurations.voyager-test.config.system.build.installTest
```

| Script | Does |
|---|---|
| `bootstrap-secrets.sh` | Generates keys outside this repo and the encrypted secrets file in a separate private repo |
| `set-secret.sh` | Stores one secret in the secrets file, prompting for the value |
| `set-console-password.sh` | Sets the console and sudo password (stored as a hash in the secrets file) |
| `set-disks.sh` | Reads the disk IDs from the machine in the installer into the private repo |
| `install.sh` | Runs nixos-anywhere (`first` or `reinstall`) |
| `deploy.sh` | Copies the secrets file to the machine, then `nixos-rebuild` |
| `add-argocd-key.sh` | Creates the deploy key for the cluster repo |

No secrets live here, encrypted or not. The install and recovery runbook is
kept privately with them.
