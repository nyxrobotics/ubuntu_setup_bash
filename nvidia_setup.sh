#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

usage() {
    cat <<'EOF'
Usage: ./nvidia_setup.sh [OPTIONS]

Dedicated NVIDIA driver, CUDA, cuDNN, Jetson, and GPU setup entrypoint.
Automatically detects GPU generation (Blackwell/Ada/Ampere/Turing/Volta/Pascal/Maxwell/Kepler/Jetson)
and selects open vs proprietary kernel modules, PRIME setup for hybrid laptops, and pinned versions.

Profiles (--profile <name>):
  default / auto    Auto-detect OS, arch, and GPU generation:
                      - Jetson (aarch64): JetPack CUDA & libgomp paths
                      - Ubuntu 22.04 (reproducible host PC pin in config/nvidia/ubuntu2204.env):
                          * Blackwell/Ada/Ampere/Turing: nvidia-driver-580-open=580.196.07-0ubuntu0.22.04.1
                            + CUDA 12.8.1 toolkit (skip CUDA with --driver-only)
                          * Volta/Pascal/Maxwell: nvidia-driver-580=580.196.07-0ubuntu0.22.04.1 (proprietary)
                            + CUDA 12.8.1 toolkit
                          * Kepler: nvidia-driver-470=470.256.02-0ubuntu0.22.04.6 + CUDA 11.8
                          * Hybrid GPU (Intel/AMD + NVIDIA): nvidia-prime=0.8.17.1 + prime-select nvidia
                      - Ubuntu 24.04: GPU-aware Ubuntu official 580/570 driver + CUDA 12.8 toolkit
  rtx5000-cuda128   Ubuntu 22.04/24.04: NVIDIA repo CUDA 12.8 + cuDNN 9 + nvidia-driver-570-open
  rtx4000-cuda128   Ubuntu 22.04: NVIDIA repo pinned CUDA 12.8.1 + nvidia-driver-580-open (580.159.04)
  rtx4000-cuda122   Ubuntu 22.04: NVIDIA repo pinned CUDA 12.2.2 + nvidia-driver-550-open (550.163.01)
  cuda128-pinned    Ubuntu 22.04/20.04: NVIDIA repo pinned CUDA 12.8.0 + nvidia-driver-570-open (570.133.20)
  cuda126-pinned    Ubuntu 24.04: NVIDIA repo pinned CUDA 12.6.3 + nvidia-driver-560-open (560.35.05)
  cuda118-pinned    Ubuntu 20.04: NVIDIA repo pinned CUDA 11.8.0 + nvidia-driver-550 (550.90.07)
  jetson            Jetson (aarch64): configure CUDA & libgomp paths in ~/.bashrc

Options:
  --detect-gpu      Detect GPU generation & recommended driver/CUDA and exit
  --profile <name>  Installation profile (default: auto)
  --gpu-gen <arch>  Override GPU generation (blackwell|ada|ampere|turing|volta|pascal|maxwell|kepler)
  --driver-only     Install only the pinned NVIDIA driver (+ PRIME if hybrid), skip CUDA toolkit
  --cuda <ver>      Override CUDA version for 'auto' profile (e.g. 12.8, 12.6, 12.2)
  --driver <pkg>    Override driver package for 'auto' profile (e.g. nvidia-driver-580-open)
  --cudnn           Also install cuDNN (cudnn) with 'auto' profile
  --strict-pin      Fail instead of falling back if exact pinned Ubuntu version is not in APT cache
  --skip-purge      Do not purge existing NVIDIA/CUDA packages before installing
  --no-hold         Do not apt-mark hold installed NVIDIA/CUDA packages
  --force           Bypass GPU generation compatibility guardrails
  --remove          Remove/purge all NVIDIA & CUDA packages
  --primary-gpu     Configure Xorg PrimaryGPU "yes" (/etc/X11/xorg.conf.d/10-nvidia.conf)
  --torch           Install PyTorch wheel matching installed CUDA version
  --gazebo          Add NVIDIA PRIME render offload env vars for Gazebo to ~/.bashrc
  --list-profiles   Show available profiles and exit
  --dry-run         Print commands without making changes
  -h, --help        Show this help message

Examples:
  ./nvidia_setup.sh --detect-gpu
  ./nvidia_setup.sh --driver-only                # Exact host PC driver reproduction (580.196.07 + PRIME)
  ./nvidia_setup.sh                              # Auto GPU detection + pinned driver + CUDA 12.8.1
  ./nvidia_setup.sh --strict-pin --dry-run
  ./nvidia_setup.sh --gpu-gen pascal --dry-run   # Preview proprietary driver selection for GTX 10xx
  ./nvidia_setup.sh --profile rtx4000-cuda128
  ./nvidia_setup.sh --remove
  ./nvidia_setup.sh --torch --gazebo
EOF
}

list_profiles() {
    cat <<'EOF'
Available NVIDIA/CUDA profiles:
  default / auto    GPU-aware setup (Ubuntu 22.04 pinned to host PC 580.196.07-0ubuntu0.22.04.1 + CUDA 12.8.1)
  rtx5000-cuda128   Ubuntu 22.04/24.04: NVIDIA repo CUDA 12.8 + cuDNN 9 + nvidia-driver-570-open
  rtx4000-cuda128   Ubuntu 22.04: NVIDIA repo pinned CUDA 12.8.1 + nvidia-driver-580-open (580.159.04)
  rtx4000-cuda122   Ubuntu 22.04: NVIDIA repo pinned CUDA 12.2.2 + nvidia-driver-550-open (550.163.01)
  cuda128-pinned    Ubuntu 22.04/20.04: NVIDIA repo pinned CUDA 12.8.0 + nvidia-driver-570-open (570.133.20)
  cuda126-pinned    Ubuntu 24.04: NVIDIA repo pinned CUDA 12.6.3 + nvidia-driver-560-open (560.35.05)
  cuda118-pinned    Ubuntu 20.04: NVIDIA repo pinned CUDA 11.8.0 + nvidia-driver-550 (550.90.07)
  jetson            Jetson (aarch64): JetPack CUDA & libgomp paths
EOF
}

PROFILE=""
CUDA_VER=""
DRIVER_PKG=""
GPU_GEN=""
DRIVER_ONLY=0
WITH_CUDNN=0
STRICT_PIN=0
SKIP_PURGE=0
NO_HOLD=0
FORCE=0
DO_DETECT=0
DO_REMOVE=0
DO_PRIMARY_GPU=0
DO_TORCH=0
DO_GAZEBO=0
EXPLICIT_INSTALL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --detect-gpu)
            DO_DETECT=1
            shift
            ;;
        --profile)
            [ $# -ge 2 ] || { log_error "--profile requires a value"; exit 1; }
            PROFILE="$2"
            EXPLICIT_INSTALL=1
            shift 2
            ;;
        --gpu-gen)
            [ $# -ge 2 ] || { log_error "--gpu-gen requires a value"; exit 1; }
            GPU_GEN="$2"
            EXPLICIT_INSTALL=1
            shift 2
            ;;
        --driver-only)
            DRIVER_ONLY=1
            EXPLICIT_INSTALL=1
            shift
            ;;
        --cuda)
            [ $# -ge 2 ] || { log_error "--cuda requires a value (e.g. 12.8)"; exit 1; }
            CUDA_VER="$2"
            EXPLICIT_INSTALL=1
            shift 2
            ;;
        --driver)
            [ $# -ge 2 ] || { log_error "--driver requires a value (e.g. nvidia-driver-580-open)"; exit 1; }
            DRIVER_PKG="$2"
            EXPLICIT_INSTALL=1
            shift 2
            ;;
        --cudnn)
            WITH_CUDNN=1
            EXPLICIT_INSTALL=1
            shift
            ;;
        --strict-pin)
            STRICT_PIN=1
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
        --force)
            FORCE=1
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

if [ "$DO_DETECT" = "1" ]; then
    bash "${MODULES_DIR}/nvidia/detect_gpu.sh"
    exit 0
fi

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
    PROFILE="${PROFILE:-auto}"
    if { [ "$PROFILE" = "default" ] || [ "$PROFILE" = "auto" ]; } && { is_jetson || [ "${ARCH}" = "arm64" ]; }; then
        PROFILE="jetson"
    fi

    if [ "$PROFILE" = "jetson" ]; then
        log_step "Configuring NVIDIA CUDA paths for Jetson / aarch64"
        bash "${MODULES_DIR}/nvidia/cuda_jetpack.sh"
    else
        log_step "Installing NVIDIA driver and CUDA (profile: ${PROFILE})"
        install_args=(--profile "$PROFILE")
        [ -n "$GPU_GEN" ] && install_args+=(--gpu-gen "$GPU_GEN")
        [ "$DRIVER_ONLY" = "1" ] && install_args+=(--driver-only)
        [ -n "$CUDA_VER" ] && install_args+=(--cuda "$CUDA_VER")
        [ -n "$DRIVER_PKG" ] && install_args+=(--driver "$DRIVER_PKG")
        [ "$WITH_CUDNN" = "1" ] && install_args+=(--cudnn)
        [ "$STRICT_PIN" = "1" ] && install_args+=(--strict-pin)
        [ "$SKIP_PURGE" = "1" ] && install_args+=(--skip-purge)
        [ "$NO_HOLD" = "1" ] && install_args+=(--no-hold)
        [ "$FORCE" = "1" ] && install_args+=(--force)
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
    log_info "Reboot your system to load the newly installed NVIDIA kernel driver, then verify with: nvidia-smi"
fi
