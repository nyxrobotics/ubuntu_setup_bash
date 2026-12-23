#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

install_dir="/opt/smartgit"
fallback_version="26_1_045"
download_page="https://www.smartgit.dev/download/"

case "${ARCH}" in
    amd64|arm64) ;;
    *)
        log_error "Unsupported architecture for SmartGit: ${ARCH}"
        exit 1
        ;;
esac

apt_install curl ca-certificates

# arm64 has no native SmartGit bundle; follow official Syntevo steps:
# strip bundled amd64 jre/ and git/ and use system arm64 OpenJDK 21 + Git.
if [ "${ARCH}" = "arm64" ]; then
    apt_install git git-lfs openjdk-21-jre
fi

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] download and install SmartGit (%s) to %s\n' "$ARCH" "$install_dir"
    exit 0
fi

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

version=$(curl -fsSL "$download_page" \
    | grep -oE 'smartgit-[0-9]+_[0-9]+_[0-9]+-linux-amd64\.tar\.gz' \
    | head -n1 \
    | grep -oE '[0-9]+_[0-9]+_[0-9]+' || true)
version="${version:-$fallback_version}"

url="https://download.smartgit.dev/smartgit/smartgit-${version}-linux-amd64.tar.gz"
log_info "Downloading SmartGit ${version} (${ARCH})..."
curl -fL "$url" -o "$tmpdir/smartgit.tar.gz"

extract_dir="$tmpdir/extract"
mkdir -p "$extract_dir"
tar -xzf "$tmpdir/smartgit.tar.gz" -C "$extract_dir"

launcher=$(find "$extract_dir" -type f -path '*/bin/smartgit.sh' | head -n1)
if [ -z "$launcher" ]; then
    log_error "bin/smartgit.sh not found in the archive."
    exit 1
fi
src_dir=$(cd "$(dirname "$launcher")/.." && pwd)

# Safe full replace on rerun (user config lives in ~/.config/smartgit)
sudo rm -rf "$install_dir"
sudo cp -a "$src_dir" "$install_dir"
sudo chown -R root:root "$install_dir"

if [ "${ARCH}" = "arm64" ]; then
    sudo rm -rf "$install_dir/jre" "$install_dir/git"
fi

if [ ! -x "$install_dir/bin/smartgit.sh" ]; then
    log_error "${install_dir}/bin/smartgit.sh is missing or not executable."
    exit 1
fi

sudo ln -sfn "$install_dir/bin/smartgit.sh" /usr/local/bin/smartgit

if [ -x "$install_dir/bin/add-menuitem.sh" ]; then
    "$install_dir/bin/add-menuitem.sh" || log_warn "Failed to add SmartGit desktop menu item."
fi

command -v smartgit >/dev/null || {
    log_error "smartgit is not on PATH."
    exit 1
}
log_info "SmartGit ${version} installed to ${install_dir} (arch: ${ARCH})"
