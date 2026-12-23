#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# Disable uvcdynctrl logging (for RealSense / webcam udev spam)
run_cmd sudo rm -f /var/log/uvcdynctrl-udev.log
run_cmd sudo ln -sfn /dev/null /var/log/uvcdynctrl-udev.log

# Restart rsyslog only if installed and active (Ubuntu 24.04 minimal may omit rsyslog)
if systemctl is-active --quiet rsyslog 2>/dev/null; then
    run_cmd sudo systemctl restart rsyslog
elif systemctl is-active --quiet syslog 2>/dev/null; then
    run_cmd sudo systemctl restart syslog
fi

# Cap systemd journal size persistently and vacuum existing archived journals
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] write /etc/systemd/journald.conf.d/size-limit.conf (SystemMaxUse=200M)\n'
else
    sudo install -d -m 0755 /etc/systemd/journald.conf.d
    printf '[Journal]\nSystemMaxUse=200M\n' | sudo tee /etc/systemd/journald.conf.d/size-limit.conf >/dev/null
fi
run_cmd sudo journalctl --vacuum-size=50M
