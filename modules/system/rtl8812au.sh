#!/bin/bash
# Realtek RTL8812AU / 8821AU USB Wi-Fi driver (aircrack-ng/rtl8812au) via DKMS.
# Optional: not run by ubuntu_setup.sh. Safe to re-run, and it repairs a kernel
# upgrade that was left half-configured because this driver failed to build.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

REPO_URL="https://github.com/aircrack-ng/rtl8812au.git"
REPO_COMMIT="734485506a30d6237c2deaad666a19f8ca5379f2" # branch v5.6.4.2
DKMS_NAME="8812au"
DKMS_VERSION="5.6.4.2_35491.20191025"
SRC_DIR="/usr/src/${DKMS_NAME}-${DKMS_VERSION}"
PATCH_FILE="${CONFIG_DIR}/patches/rtl8812au-ubuntu-6.8.0-149.patch"

require_supported_ubuntu

fetch_source() {
    if [ -d "$SRC_DIR" ]; then
        log_info "Using existing driver source: ${SRC_DIR}"
        return 0
    fi
    command -v git >/dev/null 2>&1 || apt_install git ca-certificates
    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] fetch %s@%s -> %s\n' "$REPO_URL" "$REPO_COMMIT" "$SRC_DIR"
        return 0
    fi
    local tmp
    tmp=$(mktemp -d)
    git init -q "$tmp"
    git -C "$tmp" fetch -q --depth 1 "$REPO_URL" "$REPO_COMMIT"
    git -C "$tmp" checkout -q FETCH_HEAD
    rm -rf "${tmp}/.git"
    sudo cp -r --no-preserve=ownership "$tmp" "$SRC_DIR"
    sudo chmod 0755 "$SRC_DIR"
    rm -rf "$tmp"
}

# Ubuntu's 6.8.0-149 backported the 6.13 set_monitor_channel() signature.
patch_source() {
    if grep -qs 'UTS_UBUNTU_RELEASE_ABI >= 149' "${SRC_DIR}/os_dep/linux/ioctl_cfg80211.c"; then
        log_info "Kernel 6.8.0-149 patch is already applied."
        return 0
    fi
    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] patch %s with %s\n' "$SRC_DIR" "$PATCH_FILE"
        return 0
    fi
    if ! patch -d "$SRC_DIR" -p1 --forward --dry-run -s < "$PATCH_FILE" >/dev/null; then
        log_error "${PATCH_FILE} does not apply to ${SRC_DIR}; check the driver source."
        return 1
    fi
    sudo patch -d "$SRC_DIR" -p1 --forward < "$PATCH_FILE"
}

build_for_all_kernels() {
    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] dkms add/install %s/%s for every kernel with headers\n' "$DKMS_NAME" "$DKMS_VERSION"
        return 0
    fi
    if [ -z "$(dkms status "${DKMS_NAME}/${DKMS_VERSION}")" ]; then
        sudo dkms add "${DKMS_NAME}/${DKMS_VERSION}"
    fi

    local build kernel failed=()
    for build in /lib/modules/*/build; do
        [ -d "$build" ] || continue
        kernel=$(basename "$(dirname "$build")")
        if dkms status "${DKMS_NAME}/${DKMS_VERSION}" -k "$kernel" | grep -q ': installed'; then
            log_info "Already installed for ${kernel}"
            continue
        fi
        sudo dkms install "${DKMS_NAME}/${DKMS_VERSION}" -k "$kernel" || failed+=("$kernel")
    done

    if [ "${#failed[@]}" -gt 0 ]; then
        log_error "Driver build failed for: ${failed[*]} (see /var/lib/dkms/${DKMS_NAME}/${DKMS_VERSION}/build/make.log)"
        return 1
    fi
}

# The source must be patched before touching apt: with a half-configured kernel,
# any apt-get install retries the DKMS build and fails.
fetch_source
patch_source
run_cmd sudo dpkg --configure -a

apt_install dkms build-essential
if [ ! -d "/lib/modules/$(uname -r)/build" ]; then
    apt_install "linux-headers-$(uname -r)"
fi
build_for_all_kernels

log_info "RTL8812AU driver is ready. Reboot or re-plug the adapter to load it."
if command -v mokutil >/dev/null 2>&1 && mokutil --sb-state 2>/dev/null | grep -q enabled; then
    log_info "Secure Boot is enabled: the DKMS signing key (MOK) must be enrolled for the module to load."
fi
