#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# Installs clean sourcing lines for aliases/*.sh into ~/.bashrc.
# Usage: bash modules/ros/setup_aliases.sh [ros2|ros1|conda|cuda|gz_usd|hstr|pip ...]
# Without arguments, installs ros2, pip, and conda aliases.

if [ $# -gt 0 ]; then
    TARGETS=("$@")
else
    TARGETS=(ros2 pip conda)
fi

lines=()
for name in "${TARGETS[@]}"; do
    if [ "$name" = "--dry-run" ]; then
        DRY_RUN=1
        export DRY_RUN
        continue
    fi
    alias_file="${ALIASES_DIR}/${name}.sh"
    if [ ! -f "$alias_file" ]; then
        log_error "Alias file not found: ${alias_file}"
        exit 1
    fi
    lines+=("[ -f \"${alias_file}\" ] && source \"${alias_file}\"")
done

block_content=$(printf '%s\n' "${lines[@]}")
upsert_bashrc_block "aliases" "$block_content"
log_info "Configured aliases (${TARGETS[*]}) in ~/.bashrc. Run 'source ~/.bashrc' to apply."
