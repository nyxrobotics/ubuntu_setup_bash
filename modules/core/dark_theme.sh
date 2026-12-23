#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

# >>> Dark Theme (works on Ubuntu 20.04, 22.04, and 24.04)
gsettings_set org.gnome.desktop.interface gtk-theme "'Yaru-dark'"
gsettings_set org.gnome.desktop.interface color-scheme "'prefer-dark'"
gsettings_reset org.gnome.shell.ubuntu color-scheme
