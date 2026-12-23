#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

# Ubuntu 22.04 (jammy) and 24.04 (noble) include hstr in the official universe repository.
# ppa:ultradvorka/ppa does not provide Ubuntu 24.04 packages, so only use it as a fallback on 20.04.
apt_update_once
if ! apt_pkg_exists hstr; then
    if [ "${UBUNTU_VERSION}" = "20.04" ]; then
        run_cmd sudo add-apt-repository -y ppa:ultradvorka/ppa
        apt_update_force
    else
        run_cmd sudo add-apt-repository -y universe || true
        apt_update_force
    fi
fi

apt_install hstr

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] upsert hstr configuration into ~/.bashrc\n'
elif command -v hstr >/dev/null 2>&1; then
    hstr_cfg=$(hstr --show-configuration)
    # Remove legacy unmanaged block only if not yet managed, avoid duplicating
    if ! grep -Fxq "# HSTR configuration - add this to ~/.bashrc" "$HOME/.bashrc" 2>/dev/null \
       || grep -Fxq "# >>> ubuntu_setup_bash: hstr >>>" "$HOME/.bashrc" 2>/dev/null; then
        upsert_bashrc_block "hstr" "$hstr_cfg"
    else
        log_info "Legacy HSTR configuration already exists in ~/.bashrc; leaving as-is."
    fi
fi
