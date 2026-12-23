#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

PROFILE="default"
CUDA_VER="12.8"
DRIVER_PKG="nvidia-driver-570-open"
WITH_CUDNN=0
SKIP_PURGE=0
NO_HOLD=0

while [ $# -gt 0 ]; do
    case "$1" in
        --profile)
            PROFILE="$2"
            shift 2
            ;;
        --cuda)
            CUDA_VER="$2"
            shift 2
            ;;
        --driver)
            DRIVER_PKG="$2"
            shift 2
            ;;
        --cudnn)
            WITH_CUDNN=1
            shift
            ;;
        --skip-purge)
            SKIP_PURGE=1
            shift
            ;;
        --no-hold)
            NO_HOLD=1
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            export DRY_RUN
            shift
            ;;
        *)
            log_error "Unknown option for install_cuda.sh: $1"
            exit 1
            ;;
    esac
done

if [ "${ARCH}" != "amd64" ]; then
    log_error "install_cuda.sh targets amd64 desktop/server GPUs (detected: ${ARCH}). Use cuda_jetpack.sh for Jetson/arm64."
    exit 1
fi

case "${UBUNTU_REPO_TAG}" in
    ubuntu2004|ubuntu2204|ubuntu2404) ;;
    *)
        log_error "Unsupported Ubuntu version for NVIDIA CUDA repo: ${UBUNTU_VERSION} (${UBUNTU_REPO_TAG})"
        exit 1
        ;;
esac

# Install compiler toolchain & kernel headers for DKMS builds
if apt_pkg_exists gcc-12; then
    apt_install gcc-12 g++-12
    export CC=gcc-12
    export CXX=g++-12
else
    apt_install build-essential
fi
apt_install "linux-headers-$(uname -r)" wget ca-certificates || apt_install wget ca-certificates

# Purge existing NVIDIA/CUDA packages unless skipped
if [ "$SKIP_PURGE" = "0" ]; then
    bash "${SCRIPT_DIR}/remove_nvidia.sh"
fi

# Install OS-version-specific cuda-keyring (avoids colliding across 20.04/22.04/24.04)
keyring_dir="$HOME/lib/nvidia"
keyring_deb="${keyring_dir}/cuda-keyring_1.1-1_all_${UBUNTU_REPO_TAG}.deb"
keyring_url="https://developer.download.nvidia.com/compute/cuda/repos/${UBUNTU_REPO_TAG}/x86_64/cuda-keyring_1.1-1_all.deb"

run_cmd mkdir -p "$keyring_dir"
if [ ! -f "$keyring_deb" ]; then
    run_cmd wget -q -O "$keyring_deb" "$keyring_url"
fi
run_cmd sudo dpkg -i "$keyring_deb"
apt_update_force

INSTALL_PKGS=()
HOLD_PKGS=()
CUDA_PATH_VER=""

case "$PROFILE" in
    default)
        CUDA_PATH_VER="$CUDA_VER"
        cuda_dash="${CUDA_VER//./-}"
        INSTALL_PKGS=(
            "cuda-toolkit-${cuda_dash}"
            "${DRIVER_PKG}"
        )
        HOLD_PKGS=(
            "cuda-toolkit-${cuda_dash}"
            "${DRIVER_PKG}"
        )
        if [ "$WITH_CUDNN" = "1" ]; then
            INSTALL_PKGS+=(cudnn)
            HOLD_PKGS+=(cudnn)
        fi
        ;;

    rtx5000-cuda128)
        CUDA_PATH_VER="12.8"
        INSTALL_PKGS=(
            cuda-12-8
            cuda-toolkit-12-8
            cudnn
            cuda-drivers-570
            nvidia-driver-570-open
        )
        HOLD_PKGS=(
            cuda-12-8
            cuda-toolkit-12-8
            cudnn
            cuda-drivers-570
            nvidia-driver-570-open
        )
        ;;

    rtx4000-cuda128)
        if [ "${UBUNTU_VERSION}" != "22.04" ]; then
            log_warn "Profile 'rtx4000-cuda128' has pinned versions verified on Ubuntu 22.04 (current: ${UBUNTU_VERSION})."
        fi
        CUDA_PATH_VER="12.8"
        INSTALL_PKGS=(
            cuda-toolkit-12-8=12.8.1-1
            cuda-compiler-12-8=12.8.1-1
            cuda-nvcc-12-8=12.8.93-1
            cuda-toolkit-config-common=12.8.90-1
            cuda-toolkit-12-8-config-common=12.8.90-1
            libnvidia-cfg1-580=580.159.04-1ubuntu1
            libnvidia-common-580=580.159.04-1ubuntu1
            libnvidia-compute-580=580.159.04-1ubuntu1
            libnvidia-decode-580=580.159.04-1ubuntu1
            libnvidia-encode-580=580.159.04-1ubuntu1
            libnvidia-extra-580=580.159.04-1ubuntu1
            libnvidia-fbc1-580=580.159.04-1ubuntu1
            libnvidia-gl-580=580.159.04-1ubuntu1
            nvidia-compute-utils-580=580.159.04-1ubuntu1
            nvidia-dkms-580-open=580.159.04-1ubuntu1
            nvidia-driver-580-open=580.159.04-1ubuntu1
            nvidia-kernel-common-580=580.159.04-1ubuntu1
            nvidia-kernel-source-580-open=580.159.04-1ubuntu1
            nvidia-modprobe=580.159.04-1ubuntu1
            nvidia-settings=580.159.04-1ubuntu1
            nvidia-utils-580=580.159.04-1ubuntu1
            xserver-xorg-video-nvidia-580=580.159.04-1ubuntu1
            libxnvctrl0=580.159.04-1ubuntu1
        )
        ;;

    rtx4000-cuda122)
        if [ "${UBUNTU_VERSION}" != "22.04" ]; then
            log_warn "Profile 'rtx4000-cuda122' has pinned versions verified on Ubuntu 22.04 (current: ${UBUNTU_VERSION})."
        fi
        CUDA_PATH_VER="12.2"
        INSTALL_PKGS=(
            cuda-toolkit-12-2=12.2.2-1
            cuda-compiler-12-2=12.2.2-1
            cuda-nvcc-12-2=12.2.140-1
            cuda-toolkit-config-common=12.2.140-1
            cuda-toolkit-12-2-config-common=12.2.140-1
            libnvidia-cfg1-550=550.163.01-0ubuntu1
            libnvidia-common-550=550.163.01-0ubuntu1
            libnvidia-compute-550=550.163.01-0ubuntu1
            libnvidia-decode-550=550.163.01-0ubuntu1
            libnvidia-encode-550=550.163.01-0ubuntu1
            libnvidia-extra-550=550.163.01-0ubuntu1
            libnvidia-fbc1-550=550.163.01-0ubuntu1
            libnvidia-gl-550=550.163.01-0ubuntu1
            nvidia-compute-utils-550=550.163.01-0ubuntu1
            nvidia-dkms-550-open=550.163.01-0ubuntu1
            nvidia-driver-550-open=550.163.01-0ubuntu1
            nvidia-kernel-common-550=550.163.01-0ubuntu1
            nvidia-kernel-source-550-open=550.163.01-0ubuntu1
            nvidia-modprobe=550.163.01-0ubuntu1
            nvidia-settings=550.163.01-0ubuntu1
            nvidia-utils-550=550.163.01-0ubuntu1
            xserver-xorg-video-nvidia-550=550.163.01-0ubuntu1
            libxnvctrl0=550.163.01-0ubuntu1
        )
        ;;

    cuda128-pinned)
        if [ "${UBUNTU_VERSION}" != "22.04" ] && [ "${UBUNTU_VERSION}" != "20.04" ]; then
            log_warn "Profile 'cuda128-pinned' has pinned versions verified on Ubuntu 22.04/20.04 (current: ${UBUNTU_VERSION})."
        fi
        CUDA_PATH_VER="12.8"
        INSTALL_PKGS=(
            cuda=12.8.0-1
            cuda-toolkit-12-8=12.8.0-1
            cuda-compiler-12-8=12.8.0-1
            cuda-nvcc-12-8=12.8.93-1
            cuda-12-8=12.8.0-1
            cuda-runtime-12-8=12.8.0-1
            cuda-demo-suite-12-8=12.8.90-1
            cuda-toolkit-config-common=12.8.90-1
            cuda-toolkit-12-8-config-common=12.8.90-1
            libnvidia-cfg1-570=570.133.20-0ubuntu1
            libnvidia-common-570=570.133.20-0ubuntu1
            libnvidia-compute-570=570.133.20-0ubuntu1
            libnvidia-decode-570=570.133.20-0ubuntu1
            libnvidia-encode-570=570.133.20-0ubuntu1
            libnvidia-extra-570=570.133.20-0ubuntu1
            libnvidia-fbc1-570=570.133.20-0ubuntu1
            libnvidia-gl-570=570.133.20-0ubuntu1
            nvidia-compute-utils-570=570.133.20-0ubuntu1
            nvidia-dkms-570-open=570.133.20-0ubuntu1
            nvidia-driver-570-open=570.133.20-0ubuntu1
            nvidia-kernel-common-570=570.133.20-0ubuntu1
            nvidia-kernel-source-570-open=570.133.20-0ubuntu1
            nvidia-modprobe=570.133.20-0ubuntu1
            nvidia-open=570.133.20-0ubuntu1
            nvidia-settings=570.133.20-0ubuntu1
            nvidia-utils-570=570.133.20-0ubuntu1
            xserver-xorg-video-nvidia-570=570.133.20-0ubuntu1
            libxnvctrl0=570.133.20-0ubuntu1
        )
        ;;

    cuda126-pinned)
        if [ "${UBUNTU_VERSION}" != "24.04" ]; then
            log_warn "Profile 'cuda126-pinned' has pinned versions verified on Ubuntu 24.04 (current: ${UBUNTU_VERSION})."
        fi
        CUDA_PATH_VER="12.6"
        INSTALL_PKGS=(
            cuda-12-6=12.6.3-1
            cuda-toolkit-12-6=12.6.3-1
            cuda-runtime-12-6=12.6.3-1
            cuda-toolkit-12-config-common=12.9.37-1
            cuda-toolkit-config-common=12.9.37-1
            libnvidia-cfg1-560=560.35.05-0ubuntu1
            libnvidia-common-560=560.35.05-0ubuntu1
            libnvidia-compute-560=560.35.05-0ubuntu1
            libnvidia-decode-560=560.35.05-0ubuntu1
            libnvidia-encode-560=560.35.05-0ubuntu1
            libnvidia-extra-560=560.35.05-0ubuntu1
            libnvidia-fbc1-560=560.35.05-0ubuntu1
            libnvidia-gl-560=560.35.05-0ubuntu1
            nvidia-compute-utils-560=560.35.05-0ubuntu1
            nvidia-dkms-560-open=560.35.05-0ubuntu1
            nvidia-driver-560-open=560.35.05-0ubuntu1
            nvidia-firmware-560-560.35.05=560.35.05-0ubuntu1
            nvidia-kernel-common-560=560.35.05-0ubuntu1
            nvidia-kernel-source-560-open=560.35.05-0ubuntu1
            nvidia-open=560.35.05-0ubuntu1
            nvidia-open-560=560.35.05-0ubuntu1
            nvidia-utils-560=560.35.05-0ubuntu1
            xserver-xorg-video-nvidia-560=560.35.05-0ubuntu1
        )
        ;;

    cuda118-pinned)
        if [ "${UBUNTU_VERSION}" != "20.04" ]; then
            log_warn "Profile 'cuda118-pinned' has pinned versions verified on Ubuntu 20.04 (current: ${UBUNTU_VERSION})."
        fi
        CUDA_PATH_VER="11.8"
        INSTALL_PKGS=(
            cuda=11.8.0-1
            cuda-toolkit-11-8
            cuda-compiler-11-8
            cuda-nvcc-11-8
            cuda-11-8=11.8.0-1
            cuda-runtime-11-8=11.8.0-1
            cuda-demo-suite-11-8=11.8.86-1
            cuda-drivers=550.90.07-1
            cuda-drivers-550=550.90.07-1
            cuda-toolkit-config-common=11.8.89-1
            cuda-toolkit-11-config-common=11.8.89-1
            libnvidia-cfg1-550=550.90.07-0ubuntu1
            libnvidia-common-550=550.90.07-0ubuntu1
            libnvidia-compute-550=550.90.07-0ubuntu1
            libnvidia-decode-550=550.90.07-0ubuntu1
            libnvidia-encode-550=550.90.07-0ubuntu1
            libnvidia-extra-550=550.90.07-0ubuntu1
            libnvidia-fbc1-550=550.90.07-0ubuntu1
            libnvidia-gl-550=550.90.07-0ubuntu1
            nvidia-compute-utils-550=550.90.07-0ubuntu1
            nvidia-dkms-550=550.90.07-0ubuntu1
            nvidia-driver-550=550.90.07-0ubuntu1
            nvidia-kernel-common-550=550.90.07-0ubuntu1
            nvidia-kernel-source-550=550.90.07-0ubuntu1
            nvidia-modprobe=550.90.07-0ubuntu1
            nvidia-settings=550.90.07-0ubuntu1
            nvidia-utils-550=550.90.07-0ubuntu1
            xserver-xorg-video-nvidia-550=550.90.07-0ubuntu1
            libxnvctrl0=550.90.07-0ubuntu1
        )
        ;;

    *)
        log_error "Unknown NVIDIA/CUDA profile: ${PROFILE}"
        exit 1
        ;;
esac

# Derive HOLD_PKGS by stripping '=version' from INSTALL_PKGS if not explicitly set
if [ "${#HOLD_PKGS[@]}" -eq 0 ]; then
    for pkg in "${INSTALL_PKGS[@]}"; do
        HOLD_PKGS+=("${pkg%%=*}")
    done
fi

run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    --allow-downgrades --allow-change-held-packages \
    "${INSTALL_PKGS[@]}"

if [ "$NO_HOLD" = "0" ] && [ "${#HOLD_PKGS[@]}" -gt 0 ]; then
    run_cmd sudo apt-mark hold "${HOLD_PKGS[@]}"
fi

# Update CUDA paths in ~/.bashrc idempotently (replaces previous managed CUDA version)
cuda_block=$(cat <<EOF
## CUDA and cuDNN paths
export PATH="/usr/local/cuda-${CUDA_PATH_VER}/bin:\${PATH}"
export LD_LIBRARY_PATH="/usr/local/cuda-${CUDA_PATH_VER}/lib64:\${LD_LIBRARY_PATH:-}"
EOF
)
upsert_bashrc_block "cuda" "$cuda_block"

# Reinstall Xorg input drivers if Xorg is installed (prevents broken keyboard/mouse after driver swap)
if dpkg -s xserver-xorg-core >/dev/null 2>&1; then
    run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall xserver-xorg-input-all
fi
