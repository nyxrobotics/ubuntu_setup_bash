#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# >>> Configure APT periodic/auto-upgrade settings to disabled (without re-installing unattended-upgrades)
run_cmd sudo install -o root -g root -m 0644 "${CONFIG_DIR}/apt/10periodic" /etc/apt/apt.conf.d/10periodic
run_cmd sudo install -o root -g root -m 0644 "${CONFIG_DIR}/apt/20auto-upgrades" /etc/apt/apt.conf.d/20auto-upgrades
run_cmd sudo install -o root -g root -m 0644 "${CONFIG_DIR}/apt/99update-notifier" /etc/apt/apt.conf.d/99update-notifier

# >>> Ensure periodic apt timers are disabled
for unit in apt-daily.service apt-daily-upgrade.service apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service; do
    if systemctl list-unit-files "$unit" >/dev/null 2>&1; then
        run_cmd sudo systemctl disable --now "$unit" || true
    fi
done

# >>> Disable distribution release-upgrade prompt
if [ -f /etc/update-manager/release-upgrades ]; then
    run_cmd sudo sed -i 's/^Prompt=.*/Prompt=never/' /etc/update-manager/release-upgrades
fi

# >>> Disable desktop notification banners & update-notifier GUI popups
gsettings_set com.ubuntu.update-notifier no-show-notifications true
gsettings_set org.gnome.desktop.notifications show-banners false
