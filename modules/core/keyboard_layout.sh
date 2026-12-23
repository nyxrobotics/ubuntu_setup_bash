#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"
detect_os

show_help() {
    cat <<'EOF'
Usage: bash modules/core/keyboard_layout.sh [--list | --dry-run]

Run from a GNOME terminal with the keyboards connected. For each detected
physical keyboard, choose Japanese (JIS), US, or skip. Disconnected devices
with previously saved settings keep their choices.
EOF
}

case "${1:-}" in
    --help|-h) show_help; exit 0 ;;
    --list) python3 "${REPO_ROOT}/lib/keyboard_devices.py" --list; exit 0 ;;
    --dry-run) DRY_RUN=1 ;;
    '') ;;
    *) show_help >&2; exit 2 ;;
esac

if [ "${DRY_RUN}" = 1 ]; then
    if [ "${UBUNTU_SETUP_JAPANESE_INPUT_DONE:-0}" != 1 ]; then
        bash "${SCRIPT_DIR}/japanese_input.sh"
    fi
    python3 "${REPO_ROOT}/lib/keyboard_devices.py" --list
    printf '[DRY-RUN] ask JIS/US/skip for each keyboard and save its device ID\n'
    printf '[DRY-RUN] install keyd v2.6.0 if needed; apply JIS mapping only to selected devices\n'
    printf '[DRY-RUN] set GNOME and system XKB base to US; set Mozc layout to US\n'
    printf '[DRY-RUN] keep Ctrl+Space in GNOME and remove its duplicate IBus hotkey\n'
    exit 0
fi

if [ ! -t 0 ]; then
    log_error 'Run keyboard_layout from a terminal so you can choose each keyboard layout.'
    exit 1
fi
if [ "$(id -u)" -eq 0 ]; then
    log_error 'Run as your normal desktop user; the script uses sudo only where needed.'
    exit 1
fi
if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || ! has_gui_session; then
    log_error 'Run keyboard_layout from your GNOME desktop session.'
    exit 1
fi

# When run alone, prepare Mozc as well. The full setup runs this module first.
if [ "${UBUNTU_SETUP_JAPANESE_INPUT_DONE:-0}" != 1 ]; then
    bash "${SCRIPT_DIR}/japanese_input.sh"
fi

stage_dir=$(mktemp -d)
trap 'rm -rf "$stage_dir"' EXIT
python3 "${REPO_ROOT}/lib/keyboard_devices.py" --output-dir "$stage_dir"

ensure_keyd() {
    local installed_version source_dir source_hash
    installed_version=''
    if command -v keyd >/dev/null 2>&1; then
        installed_version=$(keyd -v 2>/dev/null | awk '{ sub(/^v/, "", $2); print $2; exit }')
    fi
    if [ -n "$installed_version" ] && dpkg --compare-versions "$installed_version" ge 2.6.0; then
        log_info "Using keyd ${installed_version}"
        return
    fi

    apt_install git build-essential
    source_dir="${XDG_CACHE_HOME:-$HOME/.cache}/ubuntu_setup_bash/keyd-v2.6.0"
    install -d -m 0755 "$(dirname "$source_dir")"
    if [ ! -d "$source_dir/.git" ]; then
        git clone --depth 1 --branch v2.6.0 https://github.com/rvaiya/keyd.git "$source_dir"
    fi
    source_hash=$(git -C "$source_dir" rev-parse HEAD)
    if [ "$source_hash" != '7c0aecb8bfd34dc8642bf4eefd2e59c89e61cec3' ]; then
        log_error "Unexpected keyd source revision: $source_hash"
        return 1
    fi
    make -C "$source_dir"
    sudo make -C "$source_dir" install
    log_info 'Installed keyd v2.6.0 from its official tagged source.'
}

sudo -v
ensure_keyd

if ! gsettings_has_key org.gnome.desktop.input-sources sources; then
    log_error 'GNOME input sources are unavailable.'
    exit 1
fi
previous_sources=$(gsettings get org.gnome.desktop.input-sources sources)

# keyd maps only the chosen JIS devices to a US virtual keyboard. All other
# keyboards pass through unchanged, so GNOME and Mozc must use a US base.
gsettings set org.gnome.desktop.input-sources sources "[('xkb', 'us'), ('ibus', 'mozc-jp')]"
if ! sudo bash "${REPO_ROOT}/lib/apply_keyd_layout.sh" \
    "$stage_dir" "${CONFIG_DIR}/keyd/ubuntu-setup-jp"; then
    gsettings set org.gnome.desktop.input-sources sources "$previous_sources"
    log_error 'Keyboard settings were not applied; GNOME input sources were restored.'
    exit 1
fi

sudo localectl set-x11-keymap us
python3 "${REPO_ROOT}/lib/configure_mozc_us_layout.py"
python3 "${REPO_ROOT}/lib/configure_ibus_shortcuts.py"

# Disable the former X11-only workaround if this PC has it.
if systemctl --user list-unit-files usb-keyboard-us-layout.service --no-legend 2>/dev/null \
    | grep -q '^usb-keyboard-us-layout.service'; then
    systemctl --user disable --now usb-keyboard-us-layout.service
fi

if ibus list-engine >/dev/null 2>&1; then
    ibus write-cache
    if systemctl --user is-active --quiet org.freedesktop.IBus.session.GNOME.service; then
        systemctl --user restart org.freedesktop.IBus.session.GNOME.service
    fi
fi

log_info 'Keyboard layouts are saved by device ID and apply on Xorg and Wayland.'
