#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

if [ "${ARCH}" != "amd64" ]; then
    log_error "VirtualBox official apt repository only supports amd64 (detected: ${ARCH})."
    exit 1
fi

apt_install curl ca-certificates gnupg

keyring="/usr/share/keyrings/oracle-virtualbox-2016.gpg"
install_apt_keyring "https://www.virtualbox.org/download/oracle_vbox_2016.asc" "$keyring"

repo_line="deb [arch=amd64 signed-by=${keyring}] https://download.virtualbox.org/virtualbox/debian ${UBUNTU_CODENAME} contrib"
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] write %s -> /etc/apt/sources.list.d/virtualbox.list\n' "$repo_line"
else
    printf '%s\n' "$repo_line" | sudo tee /etc/apt/sources.list.d/virtualbox.list >/dev/null
fi

apt_update_force
apt_install virtualbox-7.1
run_cmd sudo usermod -aG vboxusers "$USER" || true
log_info "VirtualBox 7.1 installed for Ubuntu ${UBUNTU_VERSION} (${UBUNTU_CODENAME})."
