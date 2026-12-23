#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# Reference: https://www.sublimetext.com/docs/linux_repositories.html
apt_install apt-transport-https ca-certificates curl gnupg

keyring="/usr/share/keyrings/sublimehq-pub.gpg"
install_apt_keyring "https://download.sublimetext.com/sublimehq-pub.gpg" "$keyring"

repo_line="deb [signed-by=${keyring}] https://download.sublimetext.com/ apt/stable/"
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] write %s -> /etc/apt/sources.list.d/sublime-text.list\n' "$repo_line"
else
    printf '%s\n' "$repo_line" | sudo tee /etc/apt/sources.list.d/sublime-text.list >/dev/null
fi

apt_update_force
# libX11 / libXtst are used directly by the license-popup cleanup plugin.
apt_install sublime-text libx11-6 libxtst6

# Force Sublime Text to run on X11/XWayland so the plugin can watch its
# windows (native Wayland windows are invisible to X11).
install_sublime_x11_launchers() {
    run_cmd mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications"

    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] write X11 wrappers -> %s/.local/bin/{subl,sublime_text}\n' "$HOME"
    else
        cat > "$HOME/.local/bin/subl" <<'EOF'
#!/bin/sh
exec env GDK_BACKEND=x11 /usr/bin/subl "$@"
EOF
        cat > "$HOME/.local/bin/sublime_text" <<'EOF'
#!/bin/sh
exec env GDK_BACKEND=x11 /opt/sublime_text/sublime_text "$@"
EOF
        chmod +x "$HOME/.local/bin/subl" "$HOME/.local/bin/sublime_text"
    fi

    if [ -f /usr/share/applications/sublime_text.desktop ]; then
        if [ "${DRY_RUN}" = "1" ]; then
            printf '[DRY-RUN] install X11 desktop entry -> %s/.local/share/applications/sublime_text.desktop\n' "$HOME"
        else
            sed 's#^Exec=/opt/sublime_text/sublime_text#Exec=env GDK_BACKEND=x11 /opt/sublime_text/sublime_text#g' \
                /usr/share/applications/sublime_text.desktop \
                > "$HOME/.local/share/applications/sublime_text.desktop"
            if command -v update-desktop-database >/dev/null 2>&1; then
                update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
            fi
        fi
    fi
}
install_sublime_x11_launchers

# Copy Sublime Text config (popup block / update check disable).
# Sublime Text 4 uses ~/.config/sublime-text, but falls back to the old
# ~/.config/sublime-text-3 directory when it exists. Install into both so
# upgrades from ST3 and existing installs are covered.
install_sublime_config() {
    local target_root="$1"
    run_cmd mkdir -p "$target_root"
    run_cmd cp -r "${CONFIG_DIR}/sublime-text/." "$target_root/"
    # Remove the legacy Python 2 plugin that fails on ST4.
    run_cmd rm -f "$target_root/Packages/User/auto-remove-sublime3-license-popup.py"
}

if [ -d "${CONFIG_DIR}/sublime-text" ]; then
    run_cmd mkdir -p "$HOME/.config"
    install_sublime_config "$HOME/.config/sublime-text"
    if [ -d "$HOME/.config/sublime-text-3" ]; then
        install_sublime_config "$HOME/.config/sublime-text-3"
    fi
fi
