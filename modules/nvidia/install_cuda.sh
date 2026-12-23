#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"
# shellcheck source=detect_gpu.sh
source "${SCRIPT_DIR}/detect_gpu.sh"
# shellcheck source=../../config/nvidia/ubuntu2204.env
source "${CONFIG_DIR}/nvidia/ubuntu2204.env"

detect_os

PROFILE="default"
CUDA_VER=""
DRIVER_PKG=""
GPU_GEN_OVERRIDE=""
DRIVER_ONLY=0
WITH_CUDNN=0
SKIP_PURGE=0
NO_HOLD=0
STRICT_PIN=0
FORCE=0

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
        --gpu-gen)
            GPU_GEN_OVERRIDE="$2"
            shift 2
            ;;
        --driver-only)
            DRIVER_ONLY=1
            shift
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
        --strict-pin)
            STRICT_PIN=1
            shift
            ;;
        --force)
            FORCE=1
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
        log_error "Unsupported Ubuntu version for NVIDIA setup: ${UBUNTU_VERSION} (${UBUNTU_REPO_TAG})"
        exit 1
        ;;
esac

# Detect GPU generation & hybrid configuration
detect_nvidia_gpu
if [ -n "$GPU_GEN_OVERRIDE" ] && [ "$GPU_GEN_OVERRIDE" != "auto" ]; then
    case "$GPU_GEN_OVERRIDE" in
        blackwell|hopper|ada|ampere|turing|volta|pascal|maxwell|kepler)
            GPU_DETECT_SOURCE="override"
            apply_gpu_recommendations "$GPU_GEN_OVERRIDE"
            ;;
        *)
            log_error "Unsupported --gpu-gen value: ${GPU_GEN_OVERRIDE}"
            exit 1
            ;;
    esac
fi

print_gpu_detection_summary

if [ "$GPU_ARCH" = "none" ] && [ "$FORCE" = "0" ]; then
    log_error "No NVIDIA GPU detected via lspci/nvidia-smi. Use --gpu-gen <arch> or --force to override."
    exit 1
fi

# Validate requested driver/CUDA against detected GPU generation
validate_gpu_compatibility() {
    local drv="$1"
    local cuda="$2"
    local is_open=0
    [[ "$drv" == *-open* ]] && is_open=1

    case "$GPU_ARCH" in
        blackwell|hopper)
            if [ -n "$drv" ] && [ "$is_open" = "0" ]; then
                log_error "GPU generation '${GPU_ARCH}' requires open kernel modules (*-open), but '${drv}' is proprietary."
                [ "$FORCE" = "1" ] || exit 1
            fi
            if [ -n "$cuda" ] && dpkg --compare-versions "$cuda" lt 12.8 2>/dev/null; then
                log_error "GPU generation '${GPU_ARCH}' requires CUDA >= 12.8 (sm_120), but CUDA '${cuda}' was requested."
                [ "$FORCE" = "1" ] || exit 1
            fi
            ;;
        volta|pascal|maxwell)
            if [ -n "$drv" ] && [ "$is_open" = "1" ]; then
                log_error "GPU generation '${GPU_ARCH}' (pre-Turing, no GSP) CANNOT use open kernel modules ('${drv}'). Use proprietary driver (without '-open')."
                [ "$FORCE" = "1" ] || exit 1
            fi
            ;;
        kepler)
            if [ -n "$drv" ] && [[ "$drv" != *470* ]]; then
                log_error "GPU generation 'kepler' requires legacy nvidia-driver-470 (requested: '${drv}')."
                [ "$FORCE" = "1" ] || exit 1
            fi
            if [ -n "$cuda" ] && dpkg --compare-versions "$cuda" ge 12.0 2>/dev/null; then
                log_error "GPU generation 'kepler' is not supported by CUDA >= 12.0 (requested: '${cuda}')."
                [ "$FORCE" = "1" ] || exit 1
            fi
            ;;
    esac
}

# Resolve a package version from APT cache: prefer exact pinned version from Ubuntu archive.
resolve_ubuntu_pkg_version() {
    local pkg="$1"
    local wanted="$2"
    local available

    if apt-cache madison "$pkg" 2>/dev/null | awk -F'|' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2}' | grep -Fxq "$wanted"; then
        printf '%s' "$wanted"
        return 0
    fi

    if [ "$STRICT_PIN" = "1" ]; then
        log_error "Strict pin failed: ${pkg}=${wanted} is not available in current APT repositories."
        return 1
    fi

    # Fallback: prefer Ubuntu official archive build (-0ubuntu*) over NVIDIA CUDA repo build (-1ubuntu*)
    available=$(apt-cache madison "$pkg" 2>/dev/null \
        | awk -F'|' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2}' \
        | grep -E -- '-0ubuntu' | head -n1 || true)
    if [ -z "$available" ]; then
        available=$(apt-cache madison "$pkg" 2>/dev/null \
            | awk -F'|' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2}' \
            | head -n1 || true)
    fi
    if [ -z "$available" ]; then
        available=$(apt-cache policy "$pkg" 2>/dev/null | awk '/Candidate:/ {print $2}')
    fi
    if [ -z "$available" ] || [ "$available" = "(none)" ]; then
        return 1
    fi

    log_warn "${pkg}=${wanted} not found in APT cache; falling back to ${pkg}=${available}."
    printf '%s' "$available"
}

# Build complete pinned Ubuntu driver package list for branch 580 or 470 (matches host PC layout)
build_ubuntu_driver_pkg_list() {
    local branch="$1"       # 580 or 470
    local flavor="$2"       # open or proprietary
    local target_ver="$3"   # exact version string or "" for candidate
    local -n out_pkgs="$4"

    local suffix=""
    [ "$flavor" = "open" ] && suffix="-open"

    local meta_pkg="nvidia-driver-${branch}${suffix}"
    local ver=""
    if [ -n "$target_ver" ]; then
        ver=$(resolve_ubuntu_pkg_version "$meta_pkg" "$target_ver")
    else
        ver=$(apt-cache madison "$meta_pkg" 2>/dev/null \
            | awk -F'|' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2}' \
            | grep -E -- '-0ubuntu' | head -n1 || true)
    fi

    local eq=""
    [ -n "$ver" ] && eq="=${ver}"

    local base_pkgs=(
        "nvidia-driver-${branch}${suffix}"
        "nvidia-dkms-${branch}${suffix}"
        "nvidia-kernel-source-${branch}${suffix}"
        "nvidia-kernel-common-${branch}"
        "nvidia-compute-utils-${branch}"
        "nvidia-utils-${branch}"
        "xserver-xorg-video-nvidia-${branch}"
        "libnvidia-cfg1-${branch}"
        "libnvidia-common-${branch}"
        "libnvidia-compute-${branch}"
        "libnvidia-decode-${branch}"
        "libnvidia-encode-${branch}"
        "libnvidia-extra-${branch}"
        "libnvidia-fbc1-${branch}"
        "libnvidia-gl-${branch}"
    )

    local p
    for p in "${base_pkgs[@]}"; do
        out_pkgs+=("${p}${eq}")
    done

    # Pin matching firmware package if present (e.g. nvidia-firmware-580-580.196.07)
    if [ -n "$ver" ] && [ "$branch" = "580" ]; then
        local upstream_ver="${ver%%-*}"
        local fw_pkg="nvidia-firmware-${branch}-${upstream_ver}"
        if apt_pkg_exists "$fw_pkg"; then
            out_pkgs+=("${fw_pkg}=${ver}")
        fi
    fi

    # Pin 32-bit companion libraries if i386 foreign architecture is enabled (matches host PC)
    if dpkg --print-foreign-architectures 2>/dev/null | grep -Fxq 'i386'; then
        local i386_pkgs=(
            "libnvidia-compute-${branch}:i386"
            "libnvidia-decode-${branch}:i386"
            "libnvidia-encode-${branch}:i386"
            "libnvidia-fbc1-${branch}:i386"
            "libnvidia-gl-${branch}:i386"
        )
        for p in "${i386_pkgs[@]}"; do
            if apt_pkg_exists "$p"; then
                out_pkgs+=("${p}${eq}")
            fi
        done
    fi

    # Supporting Ubuntu packages (nvidia-settings, libxnvctrl0, nvidia-prime for Optimus laptops)
    if [ "${UBUNTU_VERSION}" = "22.04" ]; then
        local settings_ver xnvctrl_ver prime_ver
        settings_ver=$(resolve_ubuntu_pkg_version "nvidia-settings" "${UBUNTU2204_NVIDIA_SETTINGS_VERSION}" || true)
        xnvctrl_ver=$(resolve_ubuntu_pkg_version "libxnvctrl0" "${UBUNTU2204_LIBXNVCTRL0_VERSION}" || true)
        out_pkgs+=("nvidia-settings${settings_ver:+=${settings_ver}}")
        out_pkgs+=("libxnvctrl0${xnvctrl_ver:+=${xnvctrl_ver}}")
        if [ "$GPU_HYBRID" = "1" ]; then
            prime_ver=$(resolve_ubuntu_pkg_version "nvidia-prime" "${UBUNTU2204_NVIDIA_PRIME_VERSION}" || true)
            out_pkgs+=("nvidia-prime${prime_ver:+=${prime_ver}}")
        fi
    else
        out_pkgs+=(nvidia-settings)
        [ "$GPU_HYBRID" = "1" ] && out_pkgs+=(nvidia-prime)
    fi
}

install_cuda_keyring() {
    local keyring_dir="$HOME/lib/nvidia"
    local keyring_deb="${keyring_dir}/cuda-keyring_1.1-1_all_${UBUNTU_REPO_TAG}.deb"
    local keyring_url="https://developer.download.nvidia.com/compute/cuda/repos/${UBUNTU_REPO_TAG}/x86_64/cuda-keyring_1.1-1_all.deb"

    run_cmd mkdir -p "$keyring_dir"
    if [ ! -f "$keyring_deb" ]; then
        run_cmd wget -q -O "$keyring_deb" "$keyring_url"
    fi
    run_cmd sudo dpkg -i "$keyring_deb"
    apt_update_force
}

# Install compiler toolchain & ensure kernel headers for running kernel (works with HWE and Zabbly kernels)
if apt_pkg_exists gcc-12; then
    apt_install gcc-12 g++-12
    export CC=gcc-12
    export CXX=g++-12
else
    apt_install build-essential
fi
apt_install wget ca-certificates pciutils
if [ ! -d "/lib/modules/$(uname -r)/build" ]; then
    apt_install "linux-headers-$(uname -r)" || log_warn "Could not install linux-headers-$(uname -r); ensure headers for your active kernel are installed."
fi

# Purge existing NVIDIA/CUDA packages unless skipped
if [ "$SKIP_PURGE" = "0" ]; then
    bash "${SCRIPT_DIR}/remove_nvidia.sh"
fi

DRIVER_INSTALL_PKGS=()
CUDA_INSTALL_PKGS=()
HOLD_PKGS=()
CUDA_PATH_VER=""
USE_UBUNTU_SPLIT_INSTALL=0

case "$PROFILE" in
    default|auto)
        # GPU-generation-aware reproducible setup:
        # Step 1: Install Ubuntu official driver FIRST (exact pinned versions on 22.04 matching host PC)
        # Step 2: Install CUDA Toolkit from NVIDIA cuda-keyring WITHOUT cuda-drivers (unless --driver-only)
        USE_UBUNTU_SPLIT_INSTALL=1

        if [ -n "$DRIVER_PKG" ]; then
            validate_gpu_compatibility "$DRIVER_PKG" "${CUDA_VER:-$RECOMMENDED_CUDA_VER}"
            DRIVER_INSTALL_PKGS=("$DRIVER_PKG")
            [ "$GPU_HYBRID" = "1" ] && DRIVER_INSTALL_PKGS+=(nvidia-prime)
        else
            local_branch="$RECOMMENDED_DRIVER_BRANCH"
            local_flavor="$GPU_KERNEL_FLAVOR"
            target_drv_ver=""

            if [ "${UBUNTU_VERSION}" = "22.04" ]; then
                case "$local_branch" in
                    580) target_drv_ver="${UBUNTU2204_DRIVER_580_VERSION}" ;;
                    470) target_drv_ver="${UBUNTU2204_DRIVER_470_VERSION}" ;;
                esac
            else
                # Ubuntu 24.04 / 20.04: verify branch exists in APT, fall back to 570 if 580 isn't published yet
                suffix=""
                [ "$local_flavor" = "open" ] && suffix="-open"
                if ! apt_pkg_exists "nvidia-driver-${local_branch}${suffix}"; then
                    if [ "$local_branch" = "580" ] && apt_pkg_exists "nvidia-driver-570${suffix}"; then
                        local_branch="570"
                    fi
                fi
            fi

            build_ubuntu_driver_pkg_list "$local_branch" "$local_flavor" "$target_drv_ver" DRIVER_INSTALL_PKGS
        fi

        if [ "$DRIVER_ONLY" = "0" ]; then
            CUDA_PATH_VER="${CUDA_VER:-$RECOMMENDED_CUDA_VER}"
            validate_gpu_compatibility "${DRIVER_INSTALL_PKGS[0]%%=*}" "$CUDA_PATH_VER"
            cuda_dash="${CUDA_PATH_VER//./-}"

            if [ "${UBUNTU_VERSION}" = "22.04" ] && [ "$CUDA_PATH_VER" = "12.8" ]; then
                CUDA_INSTALL_PKGS=(
                    "cuda-toolkit-12-8=${UBUNTU2204_CUDA_12_8_TOOLKIT_VERSION}"
                    "cuda-compiler-12-8=${UBUNTU2204_CUDA_12_8_COMPILER_VERSION}"
                    "cuda-nvcc-12-8=${UBUNTU2204_CUDA_12_8_NVCC_VERSION}"
                    "cuda-toolkit-config-common=${UBUNTU2204_CUDA_12_8_CONFIG_COMMON_VERSION}"
                    "cuda-toolkit-12-8-config-common=${UBUNTU2204_CUDA_12_8_CONFIG_COMMON_VERSION}"
                )
            else
                CUDA_INSTALL_PKGS=("cuda-toolkit-${cuda_dash}")
            fi
            if [ "$WITH_CUDNN" = "1" ]; then
                CUDA_INSTALL_PKGS+=(cudnn)
            fi
        fi
        ;;

    rtx5000-cuda128)
        CUDA_PATH_VER="12.8"
        validate_gpu_compatibility "nvidia-driver-570-open" "$CUDA_PATH_VER"
        CUDA_INSTALL_PKGS=(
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
        validate_gpu_compatibility "nvidia-driver-580-open" "$CUDA_PATH_VER"
        CUDA_INSTALL_PKGS=(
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
        validate_gpu_compatibility "nvidia-driver-550-open" "$CUDA_PATH_VER"
        CUDA_INSTALL_PKGS=(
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
        validate_gpu_compatibility "nvidia-driver-570-open" "$CUDA_PATH_VER"
        CUDA_INSTALL_PKGS=(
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
        validate_gpu_compatibility "nvidia-driver-560-open" "$CUDA_PATH_VER"
        CUDA_INSTALL_PKGS=(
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
        validate_gpu_compatibility "nvidia-driver-550" "$CUDA_PATH_VER"
        CUDA_INSTALL_PKGS=(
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

# Execute installation
if [ "$USE_UBUNTU_SPLIT_INSTALL" = "1" ]; then
    # 1) Install Ubuntu's official pinned driver FIRST (before adding NVIDIA's CUDA repo)
    log_step "Installing Ubuntu NVIDIA driver packages (${#DRIVER_INSTALL_PKGS[@]} packages)"
    run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
        --allow-downgrades --allow-change-held-packages \
        "${DRIVER_INSTALL_PKGS[@]}"

    for pkg in "${DRIVER_INSTALL_PKGS[@]}"; do
        HOLD_PKGS+=("${pkg%%=*}")
    done

    # Hold driver immediately so adding NVIDIA CUDA repo cannot alter driver packages
    if [ "$NO_HOLD" = "0" ] && [ "${#HOLD_PKGS[@]}" -gt 0 ]; then
        run_cmd sudo apt-mark hold "${HOLD_PKGS[@]}"
    fi

    # 2) Install CUDA Toolkit separately (unless --driver-only)
    if [ "$DRIVER_ONLY" = "0" ] && [ "${#CUDA_INSTALL_PKGS[@]}" -gt 0 ]; then
        log_step "Installing CUDA ${CUDA_PATH_VER} toolkit from NVIDIA ${UBUNTU_REPO_TAG} repository"
        install_cuda_keyring
        run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
            --allow-downgrades --allow-change-held-packages \
            "${CUDA_INSTALL_PKGS[@]}"
        if [ "$NO_HOLD" = "0" ]; then
            cuda_holds=()
            for pkg in "${CUDA_INSTALL_PKGS[@]}"; do
                cuda_holds+=("${pkg%%=*}")
            done
            run_cmd sudo apt-mark hold "${cuda_holds[@]}"
        fi
    fi
else
    # Legacy NVIDIA-CUDA-repo-bundled profiles
    install_cuda_keyring
    run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
        --allow-downgrades --allow-change-held-packages \
        "${CUDA_INSTALL_PKGS[@]}"
    for pkg in "${CUDA_INSTALL_PKGS[@]}"; do
        HOLD_PKGS+=("${pkg%%=*}")
    done
    if [ "$NO_HOLD" = "0" ] && [ "${#HOLD_PKGS[@]}" -gt 0 ]; then
        run_cmd sudo apt-mark hold "${HOLD_PKGS[@]}"
    fi
fi

# Configure PRIME on hybrid Intel/AMD + NVIDIA laptops (matches host PC `prime-select nvidia`)
if [ "$GPU_HYBRID" = "1" ]; then
    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] sudo prime-select nvidia\n'
    elif command -v prime-select >/dev/null 2>&1; then
        log_info "Hybrid GPU detected; selecting NVIDIA PRIME profile (prime-select nvidia)."
        sudo prime-select nvidia || log_warn "prime-select nvidia returned non-zero."
    fi
fi

# Update CUDA paths in ~/.bashrc when CUDA toolkit was installed
if [ "$DRIVER_ONLY" = "0" ] && [ -n "$CUDA_PATH_VER" ]; then
    cuda_block=$(cat <<EOF
## CUDA and cuDNN paths
export PATH="/usr/local/cuda-${CUDA_PATH_VER}/bin:\${PATH}"
export LD_LIBRARY_PATH="/usr/local/cuda-${CUDA_PATH_VER}/lib64:\${LD_LIBRARY_PATH:-}"
EOF
)
    upsert_bashrc_block "cuda" "$cuda_block"
fi

# Reinstall Xorg input drivers if Xorg is installed (prevents broken keyboard/mouse after driver swap)
if dpkg -s xserver-xorg-core >/dev/null 2>&1; then
    run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall xserver-xorg-input-all
fi
