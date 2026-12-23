#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

current=$(uname -r)
abi="${current%-*}"

mapfile -t remove < <(
    dpkg-query -W -f='${Package}\n' \
        'linux-image-[0-9]*' 'linux-headers-[0-9]*' \
        'linux-modules-[0-9]*' 'linux-modules-extra-[0-9]*' 2>/dev/null \
        | grep -vF "$abi" || true
)

if [ "${#remove[@]}" -gt 0 ]; then
    log_info "Purging ${#remove[@]} unused kernel packages (keeping ${current})..."
    run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get purge -y "${remove[@]}"
else
    log_info "No unused kernel packages found (current: ${current})."
fi

run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get autoremove --purge -y
apt_install "linux-headers-${current}"
