{ config, pkgs, ... }:
# Radeon 8060S and the Ryzen AI NPU (Strix Halo) set up for inference. The
# pods only need the device nodes: /dev/dri (and /dev/kfd for ROCm) for the
# GPU, /dev/accel/accel0 for the NPU, whose driver (amdxdna) the kernel loads
# on its own. Everything else that makes the hardware usable is here.
#
# BIOS, by hand: set the dedicated VRAM (UMA frame buffer) to its minimum.
# The memory below is shared dynamically and the BIOS carve-out would only
# subtract from it.
{
  hardware.enableRedistributableFirmware = true;
  hardware.graphics.enable = true;

  # Let the GPU map up to 96GiB of the 128GiB (counted in 4KiB pages). This is
  # a ceiling, not a reservation. ZFS ARC is capped at 16GiB in zfs.nix,
  # leaving about 16GiB for the OS and pods when a model fills the GPU.
  boot.kernelParams = [
    "ttm.pages_limit=25165824"
    "ttm.page_pool_size=25165824"
  ];

  # The NPU runtime needs a newer amdxdna driver than kernel 6.18 carries, so
  # AMD's current one is built for this kernel (see ./amdxdna.nix). It
  # installs under updates/, which wins over the in-tree module, and loads
  # the newer NPU firmware that linux-firmware already ships.
  boot.extraModulePackages = [
    (pkgs.callPackage ./amdxdna.nix { kernel = config.boot.kernelPackages.kernel; })
  ];

  # The NPU driver pins the memory it shares with the device, and the NPU
  # runtime refuses to start under the default 8MiB lock limit. Containers
  # inherit this limit from k3s, so raising it here is what reaches the pods.
  systemd.services.k3s.serviceConfig.LimitMEMLOCK = "infinity";

  # For the bring-up check on the host, before k8s is involved:
  #   vulkaninfo --summary
  #   nix run nixpkgs#llama-cpp-vulkan -- ...
  environment.systemPackages = with pkgs; [
    vulkan-tools
    amdgpu_top
    nvtopPackages.amd
  ];
}
