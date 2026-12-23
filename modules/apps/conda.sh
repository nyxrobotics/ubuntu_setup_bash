#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

CONDA_DIR="$HOME/anaconda3"
ANACONDA_VER="2024.06-1"

case "${UNAME_ARCH}" in
    x86_64|aarch64) ;;
    *)
        log_error "Unsupported architecture for Anaconda: ${UNAME_ARCH}"
        exit 1
        ;;
esac

apt_install wget ca-certificates

if [ ! -x "${CONDA_DIR}/bin/conda" ]; then
    installer_dir="$HOME/lib/anaconda"
    installer_file="${installer_dir}/Anaconda3-${ANACONDA_VER}-Linux-${UNAME_ARCH}.sh"
    installer_url="https://repo.anaconda.com/archive/Anaconda3-${ANACONDA_VER}-Linux-${UNAME_ARCH}.sh"

    run_cmd mkdir -p "$installer_dir"
    if [ ! -f "$installer_file" ]; then
        run_cmd wget -O "$installer_file" "$installer_url"
    fi
    run_cmd bash "$installer_file" -b -p "$CONDA_DIR"
else
    log_info "Conda already installed at ${CONDA_DIR}."
fi

if [ "${DRY_RUN}" != "1" ] && [ -x "${CONDA_DIR}/bin/conda" ]; then
    "${CONDA_DIR}/bin/conda" config --set auto_activate_base false || true
fi

conda_block=$(cat <<'EOF'
## Conda paths (ROS-safe helpers are also available in aliases/conda.sh)
if [ -d "$HOME/anaconda3/bin" ]; then
    export PATH="$HOME/anaconda3/bin:$PATH"
fi
EOF
)
upsert_bashrc_block "conda" "$conda_block"
