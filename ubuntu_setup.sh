#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

CORE_MODULES=(
    ubuntu_tools
    hstr
    sublimetext
    japanese_input
    keyboard_layout
    dark_theme
    disable_update
    popup_block
    hide_ubuntu_pro
    log_size_limit
    set_wallpaper
    consolas
    ricty
    ricty_diminished
)

usage() {
    cat <<'EOF'
Usage: ./ubuntu_setup.sh [OPTIONS]

Set up Ubuntu (22.04 / 24.04, with 20.04 compatibility) without NVIDIA drivers.
For NVIDIA drivers, CUDA, cuDNN, and GPU tools, run ./nvidia_setup.sh separately.

Options:
  --list                List available core and optional app modules
  --only m1,m2,...      Run only the specified core modules
  --skip m1,m2,...      Skip the specified core modules
  --with-apps a1,a2,... Also run optional modules from modules/apps/ (e.g. vscode,smartgit,docker,openssh)
  --dry-run             Print commands without making changes
  -h, --help            Show this help message

Examples:
  ./ubuntu_setup.sh
  ./ubuntu_setup.sh --skip ricty,consolas
  ./ubuntu_setup.sh --only japanese_input,keyboard_layout
  ./ubuntu_setup.sh --with-apps vscode,smartgit,openssh,docker
EOF
}

contains_item() {
    local needle="$1"
    shift
    local item
    for item in "$@"; do
        if [ "$item" = "$needle" ]; then
            return 0
        fi
    done
    return 1
}

list_modules() {
    echo "Core modules (modules/core/):"
    local m
    for m in "${CORE_MODULES[@]}"; do
        echo "  - ${m}"
    done
    echo
    echo "Optional app modules (modules/apps/):"
    local f
    for f in "${MODULES_DIR}/apps"/*.sh; do
        [ -f "$f" ] || continue
        echo "  - $(basename "$f" .sh)"
    done
}

ONLY_LIST=()
SKIP_LIST=()
APP_LIST=()

while [ $# -gt 0 ]; do
    case "$1" in
        --list)
            list_modules
            exit 0
            ;;
        --only)
            [ $# -ge 2 ] || { log_error "--only requires a comma-separated list"; exit 1; }
            IFS=',' read -r -a ONLY_LIST <<< "$2"
            shift 2
            ;;
        --skip)
            [ $# -ge 2 ] || { log_error "--skip requires a comma-separated list"; exit 1; }
            IFS=',' read -r -a SKIP_LIST <<< "$2"
            shift 2
            ;;
        --with-apps)
            [ $# -ge 2 ] || { log_error "--with-apps requires a comma-separated list"; exit 1; }
            IFS=',' read -r -a APP_LIST <<< "$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=1
            export DRY_RUN
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
done

require_supported_ubuntu

SELECTED_CORE=()
if [ "${#ONLY_LIST[@]}" -gt 0 ]; then
    for m in "${ONLY_LIST[@]}"; do
        if [ ! -f "${MODULES_DIR}/core/${m}.sh" ]; then
            log_error "Unknown core module: ${m}"
            exit 1
        fi
        SELECTED_CORE+=("$m")
    done
else
    SELECTED_CORE=("${CORE_MODULES[@]}")
fi

for app in "${APP_LIST[@]}"; do
    if [ ! -f "${MODULES_DIR}/apps/${app}.sh" ]; then
        log_error "Unknown app module: ${app}"
        exit 1
    fi
done

for m in "${SELECTED_CORE[@]}"; do
    if [ "${#SKIP_LIST[@]}" -gt 0 ] && contains_item "$m" "${SKIP_LIST[@]}"; then
        log_info "Skipping core module: ${m}"
        continue
    fi
    log_step "Running core module: ${m}"
    bash "${MODULES_DIR}/core/${m}.sh"
    if [ "$m" = japanese_input ]; then
        export UBUNTU_SETUP_JAPANESE_INPUT_DONE=1
    fi
done

for app in "${APP_LIST[@]}"; do
    log_step "Running optional app module: ${app}"
    bash "${MODULES_DIR}/apps/${app}.sh"
done

log_step "Ubuntu setup completed!"
log_info "If you need NVIDIA drivers or CUDA, run: ./nvidia_setup.sh --help"
