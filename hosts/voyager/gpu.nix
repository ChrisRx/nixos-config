{ pkgs, ... }:
# Radeon 8060S (Strix Halo) set up for LLM inference. The pods only need
# /dev/dri (and /dev/kfd for ROCm); everything that makes the hardware usable
# is here on the host.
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

  # For the bring-up check on the host, before k8s is involved:
  #   vulkaninfo --summary
  #   nix run nixpkgs#llama-cpp-vulkan -- ...
  environment.systemPackages = with pkgs; [
    vulkan-tools
    amdgpu_top
    nvtopPackages.amd
  ];
}
