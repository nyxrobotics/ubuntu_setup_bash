#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

if [ "${ARCH}" != "amd64" ]; then
    log_error "Azure Kinect packages in this module are amd64-only (detected: ${ARCH})."
    exit 1
fi

# Reference: https://github.com/microsoft/Azure-Kinect-Sensor-SDK/issues/1190
export DEBIAN_FRONTEND=noninteractive

apt_install curl libgl1 libxrandr2 libxinerama1 libxcursor1 libsoundio1

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] download and install Azure Kinect SDK (k4a 1.3 / k4abt 1.0)\n'
    exit 0
fi

dest="$HOME/lib/azure_kinect"
mkdir -p "$dest"

base_url="https://packages.microsoft.com/ubuntu/18.04/prod/pool/main"
debs=(
    "libk/libk4a1.3/libk4a1.3_1.3.0_amd64.deb"
    "libk/libk4a1.3-dev/libk4a1.3-dev_1.3.0_amd64.deb"
    "libk/libk4abt1.0/libk4abt1.0_1.0.0_amd64.deb"
    "libk/libk4abt1.0-dev/libk4abt1.0-dev_1.0.0_amd64.deb"
    "k/k4a-tools/k4a-tools_1.3.0_amd64.deb"
)

for rel in "${debs[@]}"; do
    fname=$(basename "$rel")
    if [ ! -f "${dest}/${fname}" ]; then
        curl -fsSL "${base_url}/${rel}" -o "${dest}/${fname}"
    fi
done

printf 'libk4a1.3 libk4a1.3/accepted-eula-hash string 0f5d5c5de396e4fee4c0753a21fee0c1ed726cf0316204edda484f08cb266d76\n' | sudo debconf-set-selections
printf 'libk4abt1.0 libk4abt1.0/accepted-eula-hash string 03a13b63730639eeb6626d24fd45cf25131ee8e8e0df3f1b63f552269b176e38\n' | sudo debconf-set-selections

for rel in "${debs[@]}"; do
    fname=$(basename "$rel")
    sudo dpkg -i "${dest}/${fname}" || true
done
sudo DEBIAN_FRONTEND=noninteractive apt-get install -f -y
