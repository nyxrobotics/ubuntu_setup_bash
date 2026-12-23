#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

if [ "${UBUNTU_VERSION}" != "20.04" ]; then
    log_warn "ROS 1 Noetic targets Ubuntu 20.04 (detected: ${UBUNTU_VERSION})."
fi

ros1_block=$(cat <<EOF
## ROS 1 Noetic paths & aliases
if [ -f "${ALIASES_DIR}/ros1.sh" ]; then
    source "${ALIASES_DIR}/ros1.sh"
fi
EOF
)
upsert_bashrc_block "ros1_noetic" "$ros1_block"
