#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

# >>> Disable animations
gsettings_set org.gnome.desktop.interface enable-animations false

# >>> Base packages (package managers, monitors, git, network tools)
apt_update_force
apt_install synaptic aptitude htop git curl wget ca-certificates software-properties-common

# >>> Install terminator and set as default terminal
apt_install terminator
gsettings_set org.gnome.desktop.default-applications.terminal exec "'/usr/bin/terminator'"
gsettings_set org.gnome.desktop.default-applications.terminal exec-arg "'-x'"

# >>> Disable crash reports (apport)
if [ -d /var/crash ]; then
    run_cmd sudo find /var/crash -mindepth 1 -maxdepth 1 -delete
fi
if systemctl list-unit-files apport.service >/dev/null 2>&1; then
    run_cmd sudo systemctl stop apport || true
    run_cmd sudo systemctl disable apport || true
fi
run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get purge -y apport python3-apport || true
run_cmd sudo DEBIAN_FRONTEND=noninteractive apt-get autoremove -y

# >>> Dock & desktop icons
gsettings_set org.gnome.shell.extensions.dash-to-dock autohide false
gsettings_set org.gnome.shell.extensions.dash-to-dock intellihide false
# Uncomment to auto-hide dock completely:
# gsettings_set org.gnome.shell.extensions.dash-to-dock dock-fixed false

gsettings_set org.gnome.shell.extensions.ding show-trash false
gsettings_set org.gnome.shell.extensions.ding show-home false
gsettings_set org.gnome.shell.extensions.ding show-volumes false

# >>> Disable lock-screen & screen blanking
gsettings_set org.gnome.desktop.session idle-delay 0
gsettings_set org.gnome.desktop.lockdown disable-lock-screen true
gsettings_set org.gnome.desktop.screensaver lock-enabled false
gsettings_set org.gnome.desktop.screensaver idle-activation-enabled false

# >>> Auto-login (GDM3, username: $USER)
if [ -d /etc/gdm3 ]; then
    if [ "${DRY_RUN}" = "1" ]; then
        printf '[DRY-RUN] install /etc/gdm3/custom.conf with AutomaticLogin=%s\n' "$USER"
    else
        tmp_gdm=$(mktemp)
        trap 'rm -f "$tmp_gdm"' EXIT
        sed "s#username#${USER}#g" "${CONFIG_DIR}/gdm3/custom.conf" > "$tmp_gdm"
        sudo install -o root -g root -m 0644 "$tmp_gdm" /etc/gdm3/custom.conf
        rm -f "$tmp_gdm"
        trap - EXIT
    fi
else
    log_info "/etc/gdm3 not present; skipping GDM3 auto-login configuration."
fi

# >>> Desktop tools (gnome-tweaks replaced gnome-tweak-tool in 22.04/24.04)
if apt_pkg_exists gnome-tweaks; then
    apt_install gnome-tweaks gparted guvcview
else
    apt_install gnome-tweak-tool gparted guvcview
fi

# >>> GIMP + HEIF/WebP image support
apt_install heif-gdk-pixbuf heif-thumbnailer
if [ "${UBUNTU_VERSION}" = "20.04" ]; then
    run_cmd sudo add-apt-repository -y ppa:ubuntuhandbook1/webp-pixbuf-loader || true
    run_cmd sudo add-apt-repository -y ppa:ubuntuhandbook1/gimp || true
    apt_update_force
    apt_install webp webp-pixbuf-loader gimp gegl
elif [ "${UBUNTU_VERSION}" = "22.04" ]; then
    run_cmd sudo add-apt-repository -y ppa:ubuntuhandbook1/gimp || true
    apt_update_force
    apt_install gimp gegl
else
    # Ubuntu 24.04+ ships recent GIMP & WebP support in official repositories
    apt_install gimp gegl webp-pixbuf-loader || apt_install gimp gegl
fi
