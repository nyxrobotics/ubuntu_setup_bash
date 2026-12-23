#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

catkin_block=$(cat <<'EOF'
## Enable catkin-tools shell verbs
if command -v catkin >/dev/null 2>&1; then
    source "$(catkin locate --shell-verbs)"
fi
EOF
)
upsert_bashrc_block "catkin_source" "$catkin_block"
