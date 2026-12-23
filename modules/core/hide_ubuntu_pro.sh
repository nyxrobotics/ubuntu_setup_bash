#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

config="/etc/apt/apt.conf.d/20apt-esm-hook.conf"
backup="${config}.bak"

if [ -e "$config" ] && [ ! -e "$backup" ]; then
    run_cmd sudo mv "$config" "$backup"
fi
run_cmd sudo install -o root -g root -m 0644 /dev/null "$config"
