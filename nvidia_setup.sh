#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

usage() {
    cat <<'EOF'
Usage: ./nvidia_setup.sh [OPTIONS]

Dedicated NVIDIA driver, CUDA, cuDNN, Jetson, and GPU setup entrypoint.
Separated from ./ubuntu_setup.sh so non-GPU / VM environments remain clean.

Profiles (--profile <name>):
  default           Auto-detect OS/arch:
                      - aarch64/Jetson: JetPack CUDA & libgomp paths
                      - amd64 Ubuntu 22.04/24.04: CUDA 12.8 + nvidia-driver-570-open (unpinned)
  rtx5000-cuda128   Ubuntu 22.04/24.04: CUDA 12.8 + cuDNN 9 + nvidia-driver-570-open
  rtx4000-cuda128   Ubuntu 22.04: pinned CUDA 12.8.1 + nvidia-driver-580-open (580.159.04)
  rtx4000-cuda122   Ubuntu 22.04: pinned CUDA 12.2.2 + nvidia-driver-550-open (550.163.01)
  cuda128-pinned    Ubuntu 22.04/20.04: pinned CUDA 12.8.0 + nvidia-driver-570-open (570.133.20)
  cuda126-pinned    Ubuntu 24.04: pinned CUDA 12.6.3 + nvidia-driver-560-open (560.35.05)
  cuda118-pinned    Ubuntu 20.04: pinned CUDA 11.8.0 + nvidia-driver-550 (550.90.07)
  jetson            Jetson (aarch64): configure CUDA & libgomp paths in ~/.bashrc

Options:
  --profile <name>  Installation profile (default: default)
  --cuda <ver>      CUDA version for 'default' profile (e.g. 12.8, 12.6, 12.4, 12.2)
  --driver <pkg>    NVIDIA driver package for 'default' profile (e.g. nvidia-driver-570-open)
  --cudnn           Also install cuDNN (cudnn) with 'default' profile
  --skip-purge      Do not purge existing NVIDIA/CUDA packages before installing
  --no-hold         Do not apt-mark hold installed NVIDIA/CUDA packages
  --remove          Remove/purge all NVIDIA & CUDA packages and exit (unless combined with install)
  --primary-gpu     Configure Xorg PrimaryGPU "yes" (10-nvidia.conf)
  --torch           Install PyTorch wheel matching installed CUDA version
  --gazebo          Add NVIDIA PRIME render offload env vars for Gazebo to ~/.bashrc
  --list-profiles   Show available profiles and exit
  --dry-run         Print commands without making changes
  -h, --help        Show this help message

Examples:
  ./nvidia_setup.sh
  ./nvidia_setup.sh --profile rtx5000-cuda128 --primary-gpu
  ./nvidia_setup.sh --profile rtx4000-cuda128
  ./nvidia_setup.sh --cuda 12.6 --driver nvidia-driver-560-open --cudnn
  ./nvidia_setup.sh --remove
  ./nvidia_setup.sh --torch --gazebo
EOF
}

list_profiles() {
    cat <<'EOF'
Available NVIDIA/CUDA profiles:
  default           Auto-detect OS/arch (Ubuntu 22.04/24.04: CUDA 12.8 + nvidia-driver-570-open; Jetson: jetpack)
  rtx5000-cuda128   Ubuntu 22.04/24.04: CUDA 12.8 + cuDNN 9 + nvidia-driver-570-open
  rtx4000-cuda128   Ubuntu 22.04: pinned CUDA 12.8.1 + nvidia-driver-580-open (580.159.04)
  rtx4000-cuda122   Ubuntu 22.04: pinned CUDA 12.2.2 + nvidia-driver-550-open (550.163.01)
  cuda128-pinned    Ubuntu 22.04/20.04: pinned CUDA 12.8.0 + nvidia-driver-570-open (570.133.20)
  cuda126-pinned    Ubuntu 24.04: pinned CUDA 12.6.3 + nvidia-driver-560-open (560.35.05)
  cuda118-pinned    Ubuntu 20.04: pinned CUDA 11.8.0 + nvidia-driver-550 (550.90.07)
  jetson            Jetson (aarch64): JetPack CUDA & libgomp paths
EOF
}

PROFILE=""
CUDA_VER=""
DRIVER_PKG=""
WITH_CUDNN=0
SKIP_PURGE=0
NO_HOLD=0
DO_REMOVE=0
DO_PRIMARY_GPU=0
DO_TORCH=0
DO_GAZEBO=0
EXPLICIT_INSTALL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --profile)
            [ $# -ge 2 ] || { log_error "--profile requires a value"; exit 1; }
            PROFILE="$2"
            EXPLICIT_INSTALL=1
            shift 2
            ;;
        --cuda)
            [ $# -ge 2 ] || { log_error "--cuda requires a value (e.g. 12.8)"; exit 1; }
            CUDA_VER="$2"
            EXPLICIT_INSTALL=1
            shift 2
            ;;
        --driver)
            [ $# -ge 2 ] || { log_error "--driver requires a value (e.g. nvidia-driver-570-open)"; exit 1; }
            DRIVER_PKG="$2"
            EXPLICIT_INSTALL=1
            shift 2
            ;;
        --cudnn)
            WITH_CUDNN=1
            EXPLICIT_INSTALL=1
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
        --remove)
            DO_REMOVE=1
            shift
            ;;
        --primary-gpu)
            DO_PRIMARY_GPU=1
            shift
            ;;
        --torch)
            DO_TORCH=1
            shift
            ;;
        --gazebo)
            DO_GAZEBO=1
            shift
            ;;
        --list-profiles)
            list_profiles
            exit 0
            ;;
        --dry-run)
            DRY_RUN=1
            export DRY_RUN
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
done

require_supported_ubuntu

# Determine whether to run driver/CUDA install:
# If user only passed action flags (--remove, --primary-gpu, --torch, --gazebo), don't force an install.
DO_INSTALL=0
if [ "$EXPLICIT_INSTALL" = "1" ]; then
    DO_INSTALL=1
elif [ "$DO_REMOVE" = "0" ] && [ "$DO_PRIMARY_GPU" = "0" ] && [ "$DO_TORCH" = "0" ] && [ "$DO_GAZEBO" = "0" ]; then
    DO_INSTALL=1
fi

if [ "$DO_REMOVE" = "1" ]; then
    log_step "Removing existing NVIDIA / CUDA packages"
    bash "${MODULES_DIR}/nvidia/remove_nvidia.sh"
fi

if [ "$DO_INSTALL" = "1" ]; then
    PROFILE="${PROFILE:-default}"
    if [ "$PROFILE" = "default" ] && { is_jetson || [ "${ARCH}" = "arm64" ]; }; then
        PROFILE="jetson"
    fi

    if [ "$PROFILE" = "jetson" ]; then
        log_step "Configuring NVIDIA CUDA paths for Jetson / aarch64"
        bash "${MODULES_DIR}/nvidia/cuda_jetpack.sh"
    else
        log_step "Installing NVIDIA driver and CUDA (profile: ${PROFILE})"
        install_args=(--profile "$PROFILE")
        [ -n "$CUDA_VER" ] && install_args+=(--cuda "$CUDA_VER")
        [ -n "$DRIVER_PKG" ] && install_args+=(--driver "$DRIVER_PKG")
        [ "$WITH_CUDNN" = "1" ] && install_args+=(--cudnn)
        [ "$SKIP_PURGE" = "1" ] && install_args+=(--skip-purge)
        [ "$NO_HOLD" = "1" ] && install_args+=(--no-hold)
        bash "${MODULES_DIR}/nvidia/install_cuda.sh" "${install_args[@]}"
    fi
fi

if [ "$DO_PRIMARY_GPU" = "1" ]; then
    log_step "Configuring NVIDIA PrimaryGPU in Xorg"
    bash "${MODULES_DIR}/nvidia/nvidia_config.sh"
fi

if [ "$DO_GAZEBO" = "1" ]; then
    log_step "Configuring NVIDIA render offload for Gazebo"
    bash "${MODULES_DIR}/nvidia/enable_nvidia_gazebo.sh"
fi

if [ "$DO_TORCH" = "1" ]; then
    log_step "Installing PyTorch for detected CUDA version"
    bash "${MODULES_DIR}/nvidia/cuda_torch.sh"
fi

log_step "NVIDIA setup completed!"
if [ "$DO_INSTALL" = "1" ] && [ "$PROFILE" != "jetson" ]; then
    log_info "Reboot your system to load the newly installed NVIDIA kernel driver, then verify with: nvidia-smi && nvcc --version"
fi
