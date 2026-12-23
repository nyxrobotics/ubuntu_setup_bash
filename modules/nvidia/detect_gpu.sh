#!/bin/bash
# Detect NVIDIA GPU generation, kernel module flavor (open vs proprietary),
# hybrid Optimus configuration, and recommended driver/CUDA versions.
#
# Can be sourced (populates GPU_* and RECOMMENDED_* variables) or executed directly.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    set -euo pipefail
fi

_DETECT_GPU_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${_DETECT_GPU_DIR}/../../lib/common.sh"

# Classify NVIDIA architecture from CUDA compute capability (e.g. "12.0", "8.9", "6.1").
classify_gpu_from_compute_cap() {
    local cap="$1"
    local major minor
    major="${cap%%.*}"
    minor="${cap#*.}"

    case "$major" in
        10|12) echo "blackwell" ;;
        9)     echo "hopper" ;;
        8)
            case "$minor" in
                9) echo "ada" ;;
                *) echo "ampere" ;;
            esac
            ;;
        7)
            case "$minor" in
                5) echo "turing" ;;
                *) echo "volta" ;;
            esac
            ;;
        6) echo "pascal" ;;
        5) echo "maxwell" ;;
        3) echo "kepler" ;;
        *) echo "unknown" ;;
    esac
}

# Classify NVIDIA architecture from GPU marketing name string (fallback / confirmation).
classify_gpu_from_name() {
    local name="$1"
    local lower
    lower=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')

    case "$lower" in
        *"rtx 50"*|*"rtx pro "*"blackwell"*|*"gb20"*|*"gb10"*|*"b200"*|*"b100"*)
            echo "blackwell" ;;
        *"h100"*|*"h200"*|*"gh200"*)
            echo "hopper" ;;
        *"rtx 40"*|*"ada generation"*|*"l40"*|*"tesla l4"*|*" l4 "*)
            echo "ada" ;;
        *"rtx 30"*|*"a100"*|*"a6000"*|*"a5000"*|*"a4000"*|*"a4500"*|*"a2000"*|*"a10"*|*"a30"*|*"a40"*)
            echo "ampere" ;;
        *"rtx 20"*|*"gtx 16"*|*"quadro rtx"*|*"tesla t4"*|*"t1000"*|*"t600"*|*"t400"*)
            echo "turing" ;;
        *"titan v"*|*"v100"*|*"gv100"*)
            echo "volta" ;;
        *"gtx 10"*|*"gt 1030"*|*"titan xp"*|*"titan x (pascal)"*|*"p100"*|*"p40"*|*"p4 "*|*"quadro p"*|*"mx150"*|*"mx250"*|*"mx350"*)
            echo "pascal" ;;
        *"gtx 9"*|*"gtx 750"*|*"gtx 745"*|*"quadro m"*|*"tesla m"*)
            echo "maxwell" ;;
        *"gtx 7"*|*"gtx 6"*|*"gt 7"*|*"quadro k"*|*"tesla k"*)
            echo "kepler" ;;
        *)
            echo "unknown" ;;
    esac
}

# Classify NVIDIA architecture from 4-hex-digit PCI device ID (vendor 10de).
# Works reliably on fresh Ubuntu installs BEFORE any NVIDIA driver or updated pci.ids is present.
classify_gpu_from_pci_id() {
    local dev_id
    dev_id=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    dev_id="${dev_id#0x}"
    dev_id="${dev_id#10de:}"

    if [[ ! "$dev_id" =~ ^[0-9a-f]{4}$ ]]; then
        echo "unknown"
        return 0
    fi

    local prefix2="${dev_id:0:2}"
    local prefix3="${dev_id:0:3}"
    local val=$((16#${dev_id}))

    # Specific Volta IDs (GV100: 1db*, 1df*) before general 1d** (Pascal GP108)
    case "$prefix3" in
        1db|1df) echo "volta"; return 0 ;;
    esac

    # Hopper GH100 (23**)
    case "$prefix2" in
        23) echo "hopper"; return 0 ;;
    esac

    # Blackwell (GB10x/GB20x: 29**, 2b**, 2c**, 2d**, 2e**, 2f** — e.g. RTX 5090 Laptop = 2c58)
    case "$prefix2" in
        29|2b|2c|2d|2e|2f) echo "blackwell"; return 0 ;;
    esac

    # Ada Lovelace (AD10x: 26**, 27**, 28**)
    case "$prefix2" in
        26|27|28) echo "ada"; return 0 ;;
    esac

    # Ampere (GA10x: 20**, 22**, 24**, 25**)
    case "$prefix2" in
        20|22|24|25) echo "ampere"; return 0 ;;
    esac

    # Turing (TU10x/TU11x: 1e**, 1f**, 21**)
    case "$prefix2" in
        1e|1f|21) echo "turing"; return 0 ;;
    esac

    # Pascal (GP10x: 1b**, 1c**, 1d** excl. Volta)
    case "$prefix2" in
        1b|1c|1d) echo "pascal"; return 0 ;;
    esac

    # Maxwell (GM10x/GM20x: 13**, 14**, 16**, 17**)
    case "$prefix2" in
        13|14|16|17) echo "maxwell"; return 0 ;;
    esac

    # Kepler (GK10x/GK110/GK20x: 0f**, 10**, 11**, 12**)
    case "$prefix2" in
        0f|10|11|12) echo "kepler"; return 0 ;;
    esac

    # Future post-Blackwell GPUs (>= 0x3000) will require open kernel modules
    if [ "$val" -ge $((16#3000)) ]; then
        echo "blackwell"
        return 0
    fi

    echo "unknown"
}

# Derive recommended driver branch, kernel module flavor, and CUDA version from GPU_ARCH.
apply_gpu_recommendations() {
    local arch="$1"
    GPU_ARCH="$arch"

    case "$arch" in
        jetson)
            GPU_KERNEL_FLAVOR="jetpack"
            RECOMMENDED_DRIVER_BRANCH="jetpack"
            RECOMMENDED_CUDA_VER="jetpack"
            ;;
        blackwell|hopper)
            # Blackwell/Hopper REQUIRE the open kernel modules and CUDA >= 12.8 (Blackwell sm_120)
            GPU_KERNEL_FLAVOR="open"
            RECOMMENDED_DRIVER_BRANCH="580"
            RECOMMENDED_CUDA_VER="12.8"
            ;;
        ada|ampere|turing)
            # Turing+ GPUs have GSP firmware and support open kernel modules (NVIDIA default since R560)
            GPU_KERNEL_FLAVOR="open"
            RECOMMENDED_DRIVER_BRANCH="580"
            RECOMMENDED_CUDA_VER="12.8"
            ;;
        volta|pascal|maxwell)
            # Pre-Turing GPUs lack GSP and CANNOT use -open kernel modules; R580 is the final branch supporting them
            GPU_KERNEL_FLAVOR="proprietary"
            RECOMMENDED_DRIVER_BRANCH="580"
            RECOMMENDED_CUDA_VER="12.8"
            ;;
        kepler)
            # Kepler requires legacy R470 proprietary driver and CUDA 11.x
            GPU_KERNEL_FLAVOR="proprietary"
            RECOMMENDED_DRIVER_BRANCH="470"
            RECOMMENDED_CUDA_VER="11.8"
            ;;
        none)
            GPU_KERNEL_FLAVOR="none"
            RECOMMENDED_DRIVER_BRANCH="none"
            RECOMMENDED_CUDA_VER="none"
            ;;
        *)
            # Conservative modern default if GPU exists but generation could not be identified
            GPU_KERNEL_FLAVOR="open"
            RECOMMENDED_DRIVER_BRANCH="580"
            RECOMMENDED_CUDA_VER="12.8"
            ;;
    esac

    export GPU_ARCH GPU_KERNEL_FLAVOR RECOMMENDED_DRIVER_BRANCH RECOMMENDED_CUDA_VER
}

detect_nvidia_gpu() {
    detect_os

    GPU_ARCH="none"
    GPU_PCI_ID=""
    GPU_NAME=""
    GPU_COMPUTE_CAP=""
    GPU_HYBRID="0"
    GPU_DETECT_SOURCE="none"

    if is_jetson; then
        GPU_NAME=$(tr -d '\0' </proc/device-tree/model 2>/dev/null || echo "NVIDIA Jetson")
        GPU_DETECT_SOURCE="tegra"
        apply_gpu_recommendations "jetson"
        export GPU_PCI_ID GPU_NAME GPU_COMPUTE_CAP GPU_HYBRID GPU_DETECT_SOURCE
        return 0
    fi

    # 1. Inspect PCI bus for NVIDIA VGA (0300) / 3D (0302) / Display (0380) controllers
    local pci_line=""
    if command -v lspci >/dev/null 2>&1; then
        pci_line=$(lspci -nn -d 10de: 2>/dev/null | grep -E '\[(0300|0302|0380)\]' | head -n1 || true)
        if [ -n "$pci_line" ]; then
            GPU_PCI_ID=$(printf '%s' "$pci_line" | grep -oE '10de:[0-9a-fA-F]{4}' | head -n1 | tr '[:upper:]' '[:lower:]' || true)
            GPU_NAME=$(printf '%s' "$pci_line" | sed -E 's/^[^:]+:[[:space:]]*//')
        fi

        # Detect hybrid Intel (8086) or AMD (1002) integrated GPU alongside NVIDIA
        if [ -n "$pci_line" ] && lspci -nn 2>/dev/null | grep -E '\[(0300|0380)\]' | grep -qiE '\[(8086|1002):'; then
            GPU_HYBRID="1"
        fi
    fi

    # 2. If nvidia-smi is already functional, read exact marketing name & compute capability
    if command -v nvidia-smi >/dev/null 2>&1; then
        local smi_line smi_name smi_cap
        smi_line=$(nvidia-smi --query-gpu=name,compute_cap --format=csv,noheader 2>/dev/null | head -n1 || true)
        if [ -n "$smi_line" ] && [[ "$smi_line" != *"NVIDIA-SMI has failed"* ]]; then
            smi_name=$(printf '%s' "$smi_line" | awk -F',' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1); print $1}')
            smi_cap=$(printf '%s' "$smi_line" | awk -F',' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2}')
            [ -n "$smi_name" ] && GPU_NAME="$smi_name"
            if [[ "$smi_cap" =~ ^[0-9]+\.[0-9]+$ ]]; then
                GPU_COMPUTE_CAP="$smi_cap"
                GPU_ARCH=$(classify_gpu_from_compute_cap "$smi_cap")
                GPU_DETECT_SOURCE="nvidia-smi"
            fi
        fi
    fi

    # 3. Fall back to PCI Device ID (works reliably before driver installation)
    if [ "$GPU_ARCH" = "none" ] || [ "$GPU_ARCH" = "unknown" ]; then
        if [ -n "$GPU_PCI_ID" ]; then
            GPU_ARCH=$(classify_gpu_from_pci_id "$GPU_PCI_ID")
            GPU_DETECT_SOURCE="lspci-id"
        fi
    fi

    # 4. Fall back to GPU name string matching
    if { [ "$GPU_ARCH" = "none" ] || [ "$GPU_ARCH" = "unknown" ]; } && [ -n "$GPU_NAME" ]; then
        local name_arch
        name_arch=$(classify_gpu_from_name "$GPU_NAME")
        if [ "$name_arch" != "unknown" ]; then
            GPU_ARCH="$name_arch"
            GPU_DETECT_SOURCE="name"
        fi
    fi

    apply_gpu_recommendations "$GPU_ARCH"
    export GPU_PCI_ID GPU_NAME GPU_COMPUTE_CAP GPU_HYBRID GPU_DETECT_SOURCE
}

print_gpu_detection_summary() {
    cat <<EOF
Detected NVIDIA GPU configuration:
  OS:                  Ubuntu ${UBUNTU_VERSION} (${UBUNTU_CODENAME}, ${ARCH})
  GPU Name:            ${GPU_NAME:-none}
  PCI ID:              ${GPU_PCI_ID:-n/a}
  Compute Capability:  ${GPU_COMPUTE_CAP:-n/a}
  Generation:          ${GPU_ARCH} (source: ${GPU_DETECT_SOURCE})
  Hybrid GPU (Optimus):${GPU_HYBRID}
  Kernel Module Type:  ${GPU_KERNEL_FLAVOR}
  Recommended Driver:  branch ${RECOMMENDED_DRIVER_BRANCH} ($([ "$GPU_KERNEL_FLAVOR" = "open" ] && echo "nvidia-driver-${RECOMMENDED_DRIVER_BRANCH}-open" || echo "nvidia-driver-${RECOMMENDED_DRIVER_BRANCH}"))
  Recommended CUDA:    ${RECOMMENDED_CUDA_VER}
EOF
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    detect_nvidia_gpu
    print_gpu_detection_summary
fi
