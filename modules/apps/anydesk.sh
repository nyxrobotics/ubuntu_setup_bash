#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

apt_install curl ca-certificates gnupg

keyring="/usr/share/keyrings/anydesk.gpg"
install_apt_keyring "https://keys.anydesk.com/repos/DEB-GPG-KEY" "$keyring"

repo_line="deb [signed-by=${keyring}] http://deb.anydesk.com/ all main"
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] write %s -> /etc/apt/sources.list.d/anydesk-stable.list\n' "$repo_line"
else
    printf '%s\n' "$repo_line" | sudo tee /etc/apt/sources.list.d/anydesk-stable.list >/dev/null
fi

apt_update_force
apt_install anydesk
