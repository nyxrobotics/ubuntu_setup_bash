#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

# Verified on Ubuntu 22.04.5 LTS host PC (needed for newer Arrow Lake / RTX 5090 Laptop hardware)
PINNED_KERNEL_2204="7.3.7-zabbly+"
PINNED_VERSION_2204="7.3.7-amd64-202611301842-ubuntu22.04"
USE_LATEST=0

for arg in "$@"; do
    case "$arg" in
        --latest)  USE_LATEST=1 ;;
        --dry-run) DRY_RUN=1; export DRY_RUN ;;
        *)
            log_error "Unknown option for zabbly_kernel.sh: $arg"
            exit 1
            ;;
    esac
done

case "${ARCH}" in
    amd64|arm64) ;;
    *)
        log_error "Zabbly kernel repository supports amd64/arm64 (detected: ${ARCH})."
        exit 1
        ;;
esac

apt_install curl ca-certificates gnupg

keyring="/etc/apt/keyrings/zabbly.asc"
sources_file="/etc/apt/sources.list.d/zabbly-kernel-stable.sources"

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] install Zabbly key -> %s and write %s (suite=%s, arch=%s)\n' \
        "$keyring" "$sources_file" "$UBUNTU_CODENAME" "$ARCH"
else
    sudo install -d -m 0755 /etc/apt/keyrings
    curl -fsSL https://pkgs.zabbly.com/key.asc | sudo tee "$keyring" >/dev/null
    sudo chmod 0644 "$keyring"
    printf '%s\n' \
        'Enabled: yes' \
        'Types: deb' \
        'URIs: https://pkgs.zabbly.com/kernel/stable' \
        "Suites: ${UBUNTU_CODENAME}" \
        'Components: main' \
        "Architectures: ${ARCH}" \
        "Signed-By: ${keyring}" \
        | sudo tee "$sources_file" >/dev/null
fi

apt_update_force

if [ "$USE_LATEST" = "0" ] && [ "${UBUNTU_VERSION}" = "22.04" ] && [ "${ARCH}" = "amd64" ] \
   && apt_pkg_exists "linux-image-${PINNED_KERNEL_2204}"; then
    log_info "Installing host-verified Zabbly kernel: ${PINNED_KERNEL_2204} (${PINNED_VERSION_2204})"
    apt_install \
        "linux-image-${PINNED_KERNEL_2204}=${PINNED_VERSION_2204}" \
        "linux-headers-${PINNED_KERNEL_2204}=${PINNED_VERSION_2204}"
else
    log_info "Installing latest linux-zabbly kernel for Ubuntu ${UBUNTU_VERSION} (${UBUNTU_CODENAME})"
    apt_install linux-zabbly
fi

log_info "Zabbly kernel installed. Reboot to boot into the new kernel before building NVIDIA DKMS modules."
