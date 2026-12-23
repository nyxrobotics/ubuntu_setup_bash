#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

install_jammy_mozc_backport() {
    local archive_url backport_version pkg
    local packages=()

    if ! apt-cache madison ibus-mozc | grep -q 'jammy-backports'; then
        case "${ARCH}" in
            amd64|i386) archive_url='http://archive.ubuntu.com/ubuntu' ;;
            *)          archive_url='http://ports.ubuntu.com/ubuntu-ports' ;;
        esac
        printf 'deb %s jammy-backports main universe\n' "$archive_url" \
            | sudo tee /etc/apt/sources.list.d/ubuntu-setup-mozc-backports.list >/dev/null
        apt_update_force
    fi

    backport_version=$(apt-cache madison ibus-mozc | awk -F '|' '
        /jammy-backports/ {
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2)
            print $2
            exit
        }
    ')
    if [ -z "$backport_version" ] || ! dpkg --compare-versions "$backport_version" ge 2.26.4317; then
        log_error 'Ubuntu 22.04 backports does not provide a Mozc version with active_on_launch.'
        return 1
    fi

    log_info "Installing official Ubuntu 22.04 backport of Mozc: ${backport_version}"
    for pkg in ibus-mozc mozc-server mozc-data mozc-utils-gui; do
        packages+=("${pkg}=${backport_version}")
    done
    # Keep an existing Emacs integration in sync with the server version.
    for pkg in emacs-mozc emacs-mozc-bin; do
        if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q '^install ok installed$'; then
            packages+=("${pkg}=${backport_version}")
        fi
    done
    sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y "${packages[@]}"
}

set_hiragana_on_launch() {
    local config_dir config_file new_config old_config had_config=0

    # Mozc uses ~/.mozc in preference to XDG_CONFIG_HOME when it exists.
    if [ -d "$HOME/.mozc" ]; then
        config_dir="$HOME/.mozc"
    else
        config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/mozc"
    fi
    config_file="${config_dir}/ibus_config.textproto"
    install -d -m 0700 "$config_dir"
    new_config=$(mktemp)
    old_config=$(mktemp)

    if [ -f "$config_file" ]; then
        had_config=1
        cp -p "$config_file" "$old_config"
        # Preserve layout and other Mozc settings, and keep only one setting.
        awk '
            !/^[[:space:]]*active_on_launch[[:space:]]*:/ { lines[++n] = $0 }
            END {
                while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--
                for (i = 1; i <= n; i++) print lines[i]
            }
        ' "$config_file" > "$new_config"
    else
        cat > "$new_config" <<'EOF'
engines {
  name : "mozc-jp"
  longname : "Mozc"
  layout : "default"
}
EOF
    fi
    if ! grep -Eq '^[[:space:]]*engines[[:space:]]*\{' "$new_config"; then
        cat >> "$new_config" <<'EOF'

engines {
  name : "mozc-jp"
  longname : "Mozc"
  layout : "default"
}
EOF
    fi
    printf '\nactive_on_launch: True\n' >> "$new_config"

    if cmp -s "$new_config" "$config_file"; then
        log_info 'Mozc already starts in Hiragana mode.'
    else
        install -m 0600 "$new_config" "$config_file"
        if ! /usr/lib/ibus-mozc/ibus-engine-mozc --xml >/dev/null 2>&1; then
            if [ "$had_config" = 1 ]; then
                cp -p "$old_config" "$config_file"
            else
                rm -f "$config_file"
            fi
            rm -f "$new_config" "$old_config"
            log_error 'Mozc rejected the new configuration; the previous file was restored.'
            return 1
        fi
        log_info "Set Mozc to start in Hiragana mode: ${config_file}"
    fi

    rm -f "$new_config" "$old_config"
}

detect_os

# Install and select IBus/Mozc. This keeps the existing physical keyboard layouts.
apt_install im-config
run_cmd im-config -n ibus

if [ "${DRY_RUN}" = 1 ]; then
    if [ "${UBUNTU_VERSION}" = '22.04' ]; then
        printf '[DRY-RUN] install Mozc from official jammy-backports\n'
    else
        apt_install ibus-mozc
    fi
    printf '[DRY-RUN] set active_on_launch: True in the existing Mozc IBus config\n'
else
    if [ "${UBUNTU_VERSION}" = '22.04' ]; then
        install_jammy_mozc_backport
    else
        apt_install ibus-mozc
    fi
    mozc_version=$(dpkg-query -W -f='${Version}' ibus-mozc)

    if dpkg --compare-versions "$mozc_version" ge 2.26.4317; then
        set_hiragana_on_launch
    else
        log_warn "Mozc ${mozc_version} does not support active_on_launch on Ubuntu ${UBUNTU_VERSION}."
    fi
fi

# Keep existing GNOME input sources and add Mozc only when missing.
if [ "${DRY_RUN}" = 1 ]; then
    printf '[DRY-RUN] configure GNOME input-sources and Ctrl+Space keybinding\n'
elif has_gui_session && gsettings_has_key org.gnome.desktop.input-sources sources; then
    input_sources=$(gsettings get org.gnome.desktop.input-sources sources)
    if [[ $input_sources != *"'mozc-jp'"* ]]; then
        if [[ $input_sources == '@a(ss) []' || $input_sources == '[]' ]]; then
            input_sources="[('xkb', 'us')]"
        fi
        gsettings set org.gnome.desktop.input-sources sources \
            "${input_sources%]}, ('ibus', 'mozc-jp')]"
    fi
else
    log_warn 'No GUI session; skipping GNOME input-sources setup.'
fi

if [ "${DRY_RUN}" = 1 ]; then
    printf '[DRY-RUN] let GNOME handle Ctrl+Space and remove the duplicate IBus shortcut\n'
elif has_gui_session; then
    python3 "${REPO_ROOT}/lib/configure_ibus_shortcuts.py"
fi

# Remove the older property watcher, which can destabilize IBus.
old_autostart="$HOME/.config/autostart/mozc-hiragana.desktop"
if [ -f "$old_autostart" ] && grep -q 'japanese-input --watch' "$old_autostart"; then
    run_cmd rm -f "$old_autostart"
fi
old_script="$HOME/.local/bin/japanese-input"
if [ -f "$old_script" ] && grep -q 'org.freedesktop.IBus.InputContext.PropertyActivate' "$old_script"; then
    run_cmd rm -f "$old_script"
fi

if [ "${DRY_RUN}" = 1 ]; then
    exit 0
fi

if has_gui_session && ibus list-engine >/dev/null 2>&1; then
    ibus write-cache
    if systemctl --user is-active --quiet org.freedesktop.IBus.session.GNOME.service; then
        systemctl --user restart org.freedesktop.IBus.session.GNOME.service
    else
        log_info 'Log out and log back in to apply the Mozc input mode.'
    fi
else
    log_info 'Log out and log back in to start IBus with the new Mozc setting.'
fi
