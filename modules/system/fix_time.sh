#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# Set hardware clock to local time (useful for Windows dual-boot)
run_cmd sudo timedatectl set-local-rtc 1 --adjust-system-clock
