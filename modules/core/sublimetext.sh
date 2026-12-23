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
# libX11 / libXtst are used directly by the license-popup cleanup plugin,
# build-essential provides gcc to build the IME preedit helper.
apt_install sublime-text libx11-6 libxtst6 build-essential

# Build the LD_PRELOAD helper that captures the GTK IME preedit string so the
# Sublime plugin can render Japanese input inline.
SUBLIME_IME_LIB="$HOME/.local/lib/sublime-ime.so"
install_sublime_ime_lib() {
    run_cmd mkdir -p "$HOME/.local/lib"
    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] gcc -shared -fPIC -O2 -o %s %s/sublime-text/sublime-ime.c -ldl\n' \
            "$SUBLIME_IME_LIB" "${CONFIG_DIR}"
        return 0
    fi
    gcc -shared -fPIC -O2 -o "$SUBLIME_IME_LIB" \
        "${CONFIG_DIR}/sublime-text/sublime-ime.c" -ldl
}
install_sublime_ime_lib

# Force Sublime Text to run on X11/XWayland so the plugin can watch its
# windows (native Wayland windows are invisible to X11). LD_PRELOAD enables
# inline Japanese IME preedit.
install_sublime_x11_launchers() {
    run_cmd mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications"

    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] write X11 wrappers -> %s/.local/bin/{subl,sublime_text}\n' "$HOME"
    else
        cat > "$HOME/.local/bin/subl" <<EOF
#!/bin/sh
exec env GDK_BACKEND=x11 LD_PRELOAD="\${LD_PRELOAD:+\${LD_PRELOAD}:}${SUBLIME_IME_LIB}" /usr/bin/subl "\$@"
EOF
        cat > "$HOME/.local/bin/sublime_text" <<EOF
#!/bin/sh
exec env GDK_BACKEND=x11 LD_PRELOAD="\${LD_PRELOAD:+\${LD_PRELOAD}:}${SUBLIME_IME_LIB}" /opt/sublime_text/sublime_text "\$@"
EOF
        chmod +x "$HOME/.local/bin/subl" "$HOME/.local/bin/sublime_text"
    fi

    if [ -f /usr/share/applications/sublime_text.desktop ]; then
        if [ "${DRY_RUN}" = "1" ]; then
            printf '[DRY-RUN] install X11 desktop entry -> %s/.local/share/applications/sublime_text.desktop\n' "$HOME"
        else
            sed "s#^Exec=/opt/sublime_text/sublime_text#Exec=${HOME}/.local/bin/sublime_text#g" \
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
    run_cmd mkdir -p "$target_root/Packages/User"
    # Only deploy the Sublime config tree, not the C helper source.
    run_cmd cp -r "${CONFIG_DIR}/sublime-text/Packages/." "$target_root/Packages/"
    # Remove the legacy Python 2 plugin that fails on ST4.
    run_cmd rm -f "$target_root/Packages/User/auto-remove-sublime3-license-popup.py"
    run_cmd rm -rf "$target_root/Packages/User/__pycache__"
}

if [ -d "${CONFIG_DIR}/sublime-text" ]; then
    run_cmd mkdir -p "$HOME/.config"
    install_sublime_config "$HOME/.config/sublime-text"
    if [ -d "$HOME/.config/sublime-text-3" ]; then
        install_sublime_config "$HOME/.config/sublime-text-3"
    fi
fi
