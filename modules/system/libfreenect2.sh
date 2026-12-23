#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

# Reference: https://www.notaboutmy.life/posts/run-kinect-2-on-ubuntu-20-lts/
apt_install git checkinstall build-essential cmake pkg-config \
    libusb-1.0-0-dev libturbojpeg0-dev libglfw3-dev libva-dev libjpeg-dev libopenni2-dev

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] clone, build, and install libfreenect2 (%s)\n' "$ARCH"
    exit 0
fi

mkdir -p "$HOME/lib"
cd "$HOME/lib"
LIBDIR=$(pwd -P)

if [ ! -d libfreenect2/.git ]; then
    git clone https://github.com/OpenKinect/libfreenect2.git
fi
cd libfreenect2
mkdir -p build && cd build
cmake .. -DCMAKE_INSTALL_PREFIX=/usr/local
make -j"$(nproc)"

sudo checkinstall --install=no --fstrans=no -yD --pkgname=libfreenect2-udev --pkgversion=1.0 \
    cp "${LIBDIR}/libfreenect2/platform/linux/udev/90-kinect2.rules" /etc/udev/rules.d/
sudo checkinstall --install=no --fstrans=no -yD --pkgname=libfreenect2 --pkgversion=1.0

sudo dpkg -i "libfreenect2-udev_1.0-1_${ARCH}.deb"
sudo dpkg -i "libfreenect2_1.0-1_${ARCH}.deb"
