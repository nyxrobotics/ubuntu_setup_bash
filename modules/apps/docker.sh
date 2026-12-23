#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

# Remove conflicting distro Docker packages if installed
for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
    if dpkg -s "$pkg" >/dev/null 2>&1; then
        run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get purge -y "$pkg" || true
    fi
done

apt_install ca-certificates curl gnupg

keyring="/usr/share/keyrings/docker-archive-keyring.gpg"
install_apt_keyring "https://download.docker.com/linux/ubuntu/gpg" "$keyring"

repo_line="deb [arch=${ARCH} signed-by=${keyring}] https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME} stable"
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] write %s -> /etc/apt/sources.list.d/docker.list\n' "$repo_line"
else
    printf '%s\n' "$repo_line" | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
fi

apt_update_force
apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

run_cmd sudo usermod -aG docker "$USER"
log_info "Docker installed. Log out and log back in (or run 'newgrp docker') to use docker without sudo."
