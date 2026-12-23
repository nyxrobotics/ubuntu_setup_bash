#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

AUTO_YES=0
for arg in "$@"; do
    case "$arg" in
        -y|--yes) AUTO_YES=1 ;;
        --dry-run) DRY_RUN=1; export DRY_RUN ;;
    esac
done

NVCC_BIN=""
if command -v nvcc >/dev/null 2>&1; then
    NVCC_BIN=$(command -v nvcc)
elif [ -x /usr/local/cuda/bin/nvcc ]; then
    NVCC_BIN="/usr/local/cuda/bin/nvcc"
fi

CUDA_VERSION=""
if [ -n "$NVCC_BIN" ]; then
    CUDA_VERSION=$("$NVCC_BIN" --version | awk '/release/ {for(i=1;i<=NF;i++) if($i=="release") {gsub(",","",$(i+1)); print $(i+1)}}')
fi

TORCH_PKGS=(torch torchvision torchaudio)
if [ -z "$CUDA_VERSION" ]; then
    log_warn "nvcc not found. Selecting CPU version of PyTorch."
    TORCH_URL="https://download.pytorch.org/whl/cpu"
else
    CUDA_MAJOR=$(echo "$CUDA_VERSION" | cut -d. -f1)
    CUDA_MINOR=$(echo "$CUDA_VERSION" | cut -d. -f2)
    CUDA_MM="${CUDA_MAJOR}.${CUDA_MINOR}"
    log_info "Detected CUDA version: ${CUDA_MM}"

    case "$CUDA_MM" in
        12.8|12.9)
            TORCH_URL="https://download.pytorch.org/whl/cu128"
            ;;
        12.6|12.7)
            TORCH_URL="https://download.pytorch.org/whl/cu126"
            ;;
        12.4|12.5)
            TORCH_URL="https://download.pytorch.org/whl/cu124"
            ;;
        12.1|12.2|12.3)
            TORCH_URL="https://download.pytorch.org/whl/cu121"
            ;;
        11.8)
            TORCH_URL="https://download.pytorch.org/whl/cu118"
            ;;
        *)
            log_warn "No official PyTorch wheel mapping for CUDA ${CUDA_MM}; falling back to CPU wheels."
            TORCH_URL="https://download.pytorch.org/whl/cpu"
            ;;
    esac
fi

PIP_CMD="pip3"
command -v pip3 >/dev/null 2>&1 || PIP_CMD="pip"

log_info "PyTorch installation details:"
log_info "  - Packages:   ${TORCH_PKGS[*]}"
log_info "  - Index URL:  ${TORCH_URL}"

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] %s install %s --index-url %s\n' "$PIP_CMD" "${TORCH_PKGS[*]}" "$TORCH_URL"
    exit 0
fi

if [ "$AUTO_YES" = "0" ]; then
    read -r -p "Proceed with PyTorch installation? (y/n): " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        log_info "Installation canceled."
        exit 0
    fi
fi

"$PIP_CMD" install "${TORCH_PKGS[@]}" --index-url "$TORCH_URL"
log_info "PyTorch installation completed."
