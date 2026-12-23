#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

WALLPAPER_FILE="${CONFIG_DIR}/wallpaper/black.png"
if [ ! -f "$WALLPAPER_FILE" ]; then
    log_error "Wallpaper file not found: ${WALLPAPER_FILE}"
    exit 1
fi

WALLPAPER_URI="'file://${WALLPAPER_FILE}'"

# Set both light and dark wallpaper URIs (Ubuntu 22.04/24.04 dark mode uses picture-uri-dark)
gsettings_set org.gnome.desktop.background picture-uri "$WALLPAPER_URI"
gsettings_set org.gnome.desktop.background picture-uri-dark "$WALLPAPER_URI"

# Hide desktop icons across GNOME versions (20.04 / 22.04 / 24.04)
gsettings_set org.gnome.desktop.background show-desktop-icons false
gsettings_set org.gnome.nautilus.desktop trash-icon-visible false
gsettings_set org.gnome.shell.extensions.ding show-trash false
gsettings_set org.gnome.shell.extensions.ding show-home false
gsettings_set org.gnome.shell.extensions.ding show-volumes false
gsettings_set org.gtk.Settings.FileChooser show-hidden true
