#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

# Detect installed JetPack CUDA directory (prefer /usr/local/cuda symlink if present)
CUDA_DIR="/usr/local/cuda"
if [ ! -d "$CUDA_DIR" ]; then
    latest_cuda=$(find /usr/local -maxdepth 1 -type d -name 'cuda-*' 2>/dev/null | sort -V | tail -n1 || true)
    if [ -n "$latest_cuda" ]; then
        CUDA_DIR="$latest_cuda"
    else
        CUDA_DIR="/usr/local/cuda-12.6"
    fi
fi

cuda_block=$(cat <<EOF
## CUDA and cuDNN paths (JetPack)
export PATH="${CUDA_DIR}/bin:\${PATH}"
export LD_LIBRARY_PATH="${CUDA_DIR}/lib64:\${LD_LIBRARY_PATH:-}"
EOF
)
upsert_bashrc_block "cuda" "$cuda_block"

if [ "${UNAME_ARCH}" = "aarch64" ]; then
    jetson_block=$(cat <<'EOF'
## Enable PyTorch on Jetson (prevent TLS libgomp error)
if [ -f /usr/lib/aarch64-linux-gnu/libgomp.so.1 ]; then
    export LD_PRELOAD="/usr/lib/aarch64-linux-gnu/libgomp.so.1${LD_PRELOAD:+:${LD_PRELOAD}}"
fi
EOF
)
    upsert_bashrc_block "jetson_torch" "$jetson_block"
fi
