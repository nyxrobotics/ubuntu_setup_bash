#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

apt_install software-properties-common
run_cmd sudo add-apt-repository -y ppa:cappelikan/ppa
apt_update_force
apt_install mainline
