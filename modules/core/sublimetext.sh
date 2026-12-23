#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# Reference: https://www.sublimetext.com/docs/linux_repositories.html
apt_install apt-transport-https ca-certificates curl gnupg

keyring="/usr/share/keyrings/sublimehq-pub.gpg"
install_apt_keyring "https://download.sublimetext.com/sublimehq-pub.gpg" "$keyring"

repo_line="deb [signed-by=${keyring}] https://download.sublimetext.com/ apt/stable/"
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] write %s -> /etc/apt/sources.list.d/sublime-text.list\n' "$repo_line"
else
    printf '%s\n' "$repo_line" | sudo tee /etc/apt/sources.list.d/sublime-text.list >/dev/null
fi

apt_update_force
apt_install sublime-text

# Copy Sublime Text 3 config (popup block)
if [ -d "${CONFIG_DIR}/sublime-text-3" ]; then
    run_cmd mkdir -p "$HOME/.config"
    run_cmd cp -r "${CONFIG_DIR}/sublime-text-3" "$HOME/.config/"
fi
