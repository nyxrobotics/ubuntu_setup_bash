#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# >>> Disable automatic updates and update-notifier popups
gsettings_set com.ubuntu.update-notifier hide-reboot-notification true
gsettings_set com.ubuntu.update-notifier no-show-notifications true

for unit in unattended-upgrades.service apt-daily.service apt-daily-upgrade.service apt-daily.timer apt-daily-upgrade.timer; do
    if systemctl list-unit-files "$unit" >/dev/null 2>&1; then
        run_cmd sudo systemctl disable --now "$unit" || true
    fi
done

run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get purge -y update-notifier update-notifier-common || true
run_cmd sudo systemctl daemon-reload || true
