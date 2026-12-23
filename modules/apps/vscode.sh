#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

case "${ARCH}" in
    amd64|arm64|armhf) ;;
    *)
        log_error "Unsupported architecture for VS Code: ${ARCH}"
        exit 1
        ;;
esac

keyring="/usr/share/keyrings/microsoft-vscode.gpg"
repository="/etc/apt/sources.list.d/vscode.sources"
legacy_repository="/etc/apt/sources.list.d/vscode.list"

apt_install curl ca-certificates gnupg
install_apt_keyring "https://packages.microsoft.com/keys/microsoft.asc" "$keyring"

# Remove legacy repos/vscode entry (arm64 updates stalled there at 1.82.0)
run_cmd sudo rm -f "$legacy_repository"

# Register current official repos/code repository in deb822 format
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] write deb822 repository -> %s (arch=%s)\n' "$repository" "$ARCH"
else
    printf '%s\n' \
        'Types: deb' \
        'URIs: https://packages.microsoft.com/repos/code' \
        'Suites: stable' \
        'Components: main' \
        "Architectures: ${ARCH}" \
        "Signed-By: ${keyring}" \
        | sudo tee "$repository" >/dev/null
fi

apt_update_force
apt_install code

# Workaround for Codex issue #33108: https://github.com/openai/codex/issues/33108
if [ "${DRY_RUN}" != "1" ] && [ -f /usr/share/applications/code.desktop ]; then
    mkdir -p "$HOME/.local/share/applications"
    cp /usr/share/applications/code.desktop "$HOME/.local/share/applications/code.desktop"
    sed -i 's#^Exec=/usr/share/code/code#Exec=/usr/bin/code#g' "$HOME/.local/share/applications/code.desktop"
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$HOME/.local/share/applications" || true
    fi
fi

if [ "${DRY_RUN}" != "1" ] && command -v code >/dev/null 2>&1; then
    log_info "Installed VS Code: $(code --version | head -n1) (arch: ${ARCH})"
fi
