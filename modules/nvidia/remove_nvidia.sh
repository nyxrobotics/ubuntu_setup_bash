#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# Unhold any held NVIDIA / CUDA / cuDNN / nsight packages safely (no shell glob expansion)
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] unhold held cuda/cudnn/nvidia/nsight/libxnvctrl packages\n'
else
    mapfile -t held_pkgs < <(
        apt-mark showhold 2>/dev/null \
            | grep -E '^(cuda|cudnn|libcudnn|libcublas|libnvidia|nvidia|xserver-xorg-video-nvidia|libxnvctrl|nsight)' \
            || true
    )
    if [ "${#held_pkgs[@]}" -gt 0 ]; then
        log_info "Unholding ${#held_pkgs[@]} held NVIDIA/CUDA packages..."
        sudo apt-mark unhold "${held_pkgs[@]}"
    fi
fi

run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get purge -y --allow-change-held-packages \
    'libxnvctrl*' '*cuda*' '*cudnn*' '*nvidia*' '*nsight*' 'libcublas*' || true

run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get autoremove -y
run_cmd sudo apt-get clean
run_cmd sudo dpkg --configure -a
run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get install -f -y
apt_update_force
