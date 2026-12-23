#!/bin/bash
# Shared helper library for ubuntu_setup_bash scripts.

# Guard against multiple sourcing
if [ -n "${_UBUNTU_SETUP_COMMON_LOADED:-}" ]; then
    return 0
fi
_UBUNTU_SETUP_COMMON_LOADED=1

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CONFIG_DIR="${REPO_ROOT}/config"
MODULES_DIR="${REPO_ROOT}/modules"
ALIASES_DIR="${REPO_ROOT}/aliases"

DRY_RUN="${DRY_RUN:-0}"

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
log_info()  { printf '[INFO] %s\n' "$*"; }
log_warn()  { printf '[WARN] %s\n' "$*" >&2; }
log_error() { printf '[ERROR] %s\n' "$*" >&2; }
log_step()  { printf '\n==> %s\n' "$*"; }

# ---------------------------------------------------------------------------
# Execution helpers
# ---------------------------------------------------------------------------
run_cmd() {
    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] %s\n' "$*"
        return 0
    fi
    "$@"
}

# ---------------------------------------------------------------------------
# OS & architecture detection
# ---------------------------------------------------------------------------
detect_os() {
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
    else
        log_error "/etc/os-release not found; cannot detect OS."
        return 1
    fi

    OS_ID="${ID:-unknown}"
    UBUNTU_VERSION="${VERSION_ID:-unknown}"
    UBUNTU_CODENAME="${UBUNTU_CODENAME:-${VERSION_CODENAME:-unknown}}"
    UBUNTU_REPO_TAG="ubuntu${UBUNTU_VERSION//./}"
    ARCH=$(dpkg --print-architecture 2>/dev/null || uname -m)
    UNAME_ARCH=$(uname -m)

    export OS_ID UBUNTU_VERSION UBUNTU_CODENAME UBUNTU_REPO_TAG ARCH UNAME_ARCH
}

require_supported_ubuntu() {
    detect_os
    if [ "${OS_ID}" != "ubuntu" ]; then
        log_warn "Detected OS '${OS_ID}' (expected 'ubuntu'). Proceeding with caution."
        return 0
    fi
    case "${UBUNTU_VERSION}" in
        20.04|22.04|24.04)
            log_info "Detected Ubuntu ${UBUNTU_VERSION} (${UBUNTU_CODENAME}, ${ARCH})"
            ;;
        *)
            log_warn "Ubuntu ${UBUNTU_VERSION} (${UBUNTU_CODENAME}) is not officially tested (targets: 22.04, 24.04, 20.04)."
            ;;
    esac
}

is_jetson() {
    [ "${UNAME_ARCH:-$(uname -m)}" = "aarch64" ] && {
        [ -f /etc/nv_tegra_release ] || grep -qi 'tegra\|jetson\|orin\|xavier' /proc/device-tree/model 2>/dev/null
    }
}

# ---------------------------------------------------------------------------
# APT helpers
# ---------------------------------------------------------------------------
apt_update_once() {
    if [ "${APT_UPDATED:-0}" = "1" ]; then
        return 0
    fi
    run_cmd sudo apt-get update
    export APT_UPDATED=1
}

apt_update_force() {
    run_cmd sudo apt-get update
    export APT_UPDATED=1
}

apt_install() {
    apt_update_once
    run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

apt_pkg_exists() {
    local pkg="$1"
    local candidate
    candidate=$(apt-cache policy "$pkg" 2>/dev/null | awk '/Candidate:/ {print $2}')
    [ -n "$candidate" ] && [ "$candidate" != "(none)" ]
}

install_apt_keyring() {
    local url="$1"
    local keyring_path="$2"
    local tmp_key

    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] install_apt_keyring %s -> %s\n' "$url" "$keyring_path"
        return 0
    fi

    tmp_key=$(mktemp)
    if ! curl -fsSL "$url" | gpg --dearmor --batch --yes --output "$tmp_key"; then
        rm -f "$tmp_key"
        log_error "Failed to fetch or dearmor GPG key from ${url}"
        return 1
    fi
    sudo install -d -m 0755 "$(dirname "$keyring_path")"
    sudo install -o root -g root -m 0644 "$tmp_key" "$keyring_path"
    rm -f "$tmp_key"
}

# ---------------------------------------------------------------------------
# GNOME / gsettings helpers (safe on headless, Wayland, and across versions)
# ---------------------------------------------------------------------------
has_gui_session() {
    command -v gsettings >/dev/null 2>&1 || return 1
    [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ] || [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]
}

gsettings_has_key() {
    local schema="$1"
    local key="$2"
    gsettings list-keys "$schema" 2>/dev/null | grep -Fxq "$key"
}

gsettings_set() {
    local schema="$1"
    local key="$2"
    local value="$3"

    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] gsettings set %s %s %s\n' "$schema" "$key" "$value"
        return 0
    fi

    if ! has_gui_session; then
        log_warn "No GUI/DBus session; skipping gsettings set ${schema} ${key}"
        return 0
    fi

    if gsettings_has_key "$schema" "$key"; then
        gsettings set "$schema" "$key" "$value"
    else
        log_info "gsettings key not present on this system, skipping: ${schema} ${key}"
    fi
}

gsettings_reset() {
    local schema="$1"
    local key="$2"

    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] gsettings reset %s %s\n' "$schema" "$key"
        return 0
    fi

    if ! has_gui_session; then
        log_warn "No GUI/DBus session; skipping gsettings reset ${schema} ${key}"
        return 0
    fi

    if gsettings_has_key "$schema" "$key"; then
        gsettings reset "$schema" "$key"
    else
        log_info "gsettings key not present on this system, skipping reset: ${schema} ${key}"
    fi
}

# ---------------------------------------------------------------------------
# Managed ~/.bashrc block helper (idempotent insert or update)
# ---------------------------------------------------------------------------
upsert_bashrc_block() {
    local block_id="$1"
    local content="$2"
    local target="${3:-$HOME/.bashrc}"
    local start_marker="# >>> ubuntu_setup_bash: ${block_id} >>>"
    local end_marker="# <<< ubuntu_setup_bash: ${block_id} <<<"
    local tmp_file

    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] upsert_bashrc_block %s -> %s\n' "$block_id" "$target"
        return 0
    fi

    touch "$target"
    tmp_file=$(mktemp)

    # Strip any existing managed block with the same id and trim trailing blank lines
    awk -v start="$start_marker" -v end="$end_marker" '
        $0 == start { skipping = 1; next }
        $0 == end   { skipping = 0; next }
        !skipping   { lines[++n] = $0 }
        END {
            while (n > 0 && lines[n] ~ /^[[:space:]]*$/) {
                n--
            }
            for (i = 1; i <= n; i++) {
                print lines[i]
            }
        }
    ' "$target" > "$tmp_file"

    {
        if [ -s "$tmp_file" ]; then
            cat "$tmp_file"
            printf '\n'
        fi
        printf '%s\n%s\n%s\n' "$start_marker" "$content" "$end_marker"
    } > "$target"

    rm -f "$tmp_file"
    log_info "Updated block '${block_id}' in ${target}"
}
