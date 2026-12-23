#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

SRC_CONFIG="/usr/share/X11/xorg.conf.d/10-nvidia.conf"
DST_DIR="/etc/X11/xorg.conf.d"
DST_CONFIG="${DST_DIR}/10-nvidia.conf"

if [ ! -f "$DST_CONFIG" ]; then
    if [ -f "$SRC_CONFIG" ]; then
        run_cmd sudo install -d -m 0755 "$DST_DIR"
        run_cmd sudo cp "$SRC_CONFIG" "$DST_CONFIG"
    else
        log_error "Neither ${DST_CONFIG} nor ${SRC_CONFIG} found. Install NVIDIA driver first."
        exit 1
    fi
fi

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] ensure Option "PrimaryGPU" "yes" inside OutputClass in %s\n' "$DST_CONFIG"
    exit 0
fi

if ! grep -q 'Section "OutputClass"' "$DST_CONFIG"; then
    log_error "'Section \"OutputClass\"' not found in ${DST_CONFIG}"
    exit 1
fi

if grep -Eq '^[[:space:]]*Option[[:space:]]+"PrimaryGPU"' "$DST_CONFIG"; then
    log_info "Option 'PrimaryGPU' is already configured in ${DST_CONFIG}."
    exit 0
fi

# Insert Option "PrimaryGPU" "yes" only before EndSection of the OutputClass section
tmp_conf=$(mktemp)
trap 'rm -f "$tmp_conf"' EXIT
awk '
    /Section "OutputClass"/ { in_output_class = 1 }
    in_output_class && /^[[:space:]]*EndSection/ {
        print "    Option \"PrimaryGPU\" \"yes\""
        in_output_class = 0
    }
    { print }
' "$DST_CONFIG" > "$tmp_conf"

sudo install -o root -g root -m 0644 "$tmp_conf" "$DST_CONFIG"
log_info "Added Option 'PrimaryGPU' 'yes' to ${DST_CONFIG}."
