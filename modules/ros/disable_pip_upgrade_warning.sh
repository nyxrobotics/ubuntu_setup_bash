#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

PIP_CMD="pip3"
command -v pip3 >/dev/null 2>&1 || PIP_CMD="pip"

## Disable pip upgrade warning
run_cmd "$PIP_CMD" config set global.disable-pip-version-check true
## Optional: setuptools >= v72 removes setuptools.command.test (needed by some legacy ROS setups)
if [ "${PIN_SETUPTOOLS:-0}" = "1" ]; then
    run_cmd "$PIP_CMD" install --break-system-packages 'setuptools==71.1.0' \
        || run_cmd "$PIP_CMD" install 'setuptools==71.1.0'
fi
