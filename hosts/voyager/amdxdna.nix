# AMD's out-of-tree amdxdna NPU driver, built against a given kernel.
#
# Used by ./gpu.nix (boot.extraModulePackages).
#
# Why it exists: the NPU runtime (FastFlowLM) needs amdxdna from kernel 7.0 or
# later together with NPU firmware 1.1 or later. Voyager stays on 6.18 for
# ZFS, whose in-tree amdxdna is too old and loads the 1.0 firmware. This
# builds the current driver for 6.18 instead; it loads the newer firmware
# (amdnpu/17f0_11/npu_7.sbin), which linux-firmware already ships.
#
# The module installs under updates/, which takes precedence over the
# in-tree one. It is rebuilt for every kernel update and may stop building
# against a future kernel: if a kernel bump fails here, remove the
# extraModulePackages entry to fall back to the in-tree driver (the NPU then
# stops working, nothing else is affected). Drop all of this once the kernel
# is 7.0 or later.
#
# Check after a reboot: `dmesg | grep amdxdna` should show driver 0.19 or
# later loading npu_7.sbin.
{
  lib,
  stdenv,
  fetchFromGitHub,
  kernel,
}:
stdenv.mkDerivation {
  pname = "amdxdna";
  version = "2.21.0-unstable-2026-12-12";

  src = fetchFromGitHub {
    owner = "amd";
    repo = "xdna-driver";
    rev = "c5a13d0b8dc068026024bd32bcb766a1298f9df9";
    hash = "sha256-Y+zOvk1nsZ1wsFIjrbDKhFBHd9JM0Hth8i11dmmjXVA=";
  };

  nativeBuildInputs = kernel.moduleBuildDependencies;
  hardeningDisable = [
    "pic"
    "format"
  ];

  postPatch = ''
    # The feature probe builds throwaway modules under /tmp, which the build
    # sandbox may not have.
    substituteInPlace drivers/accel/tools/configure_kernel.sh \
      --replace-fail "/tmp/conftest-XXXXXX" "\$TMPDIR/conftest-XXXXXX" \
      --replace-fail 'KERNEL_DIR="/lib/modules/''${KERNEL_VER}"' \
        'KERNEL_DIR="${kernel.dev}/lib/modules/${kernel.modDirVersion}"'
  '';

  makeFlags = [
    "-C"
    "drivers/accel/amdxdna"
    "KERNEL_VER=${kernel.modDirVersion}"
    "KERNEL_SRC=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
    "XDNA_DATE=20261212"
    "XDNA_HASH=c5a13d0"
  ];
  buildFlags = [ "modules" ];

  installPhase = ''
    runHook preInstall
    install -D -m 0644 drivers/accel/amdxdna/amdxdna.ko \
      $out/lib/modules/${kernel.modDirVersion}/updates/amdxdna.ko
    install -D -m 0644 drivers/accel/amdxdna/config_kernel.h $out/share/amdxdna/config_kernel.h
    runHook postInstall
  '';

  meta = {
    description = "AMD XDNA NPU kernel driver (out of tree)";
    homepage = "https://github.com/amd/xdna-driver";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" ];
  };
}
