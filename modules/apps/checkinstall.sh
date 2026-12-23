#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

apt_install build-essential git checkinstall gettext patch

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] build patched checkinstall 1.6.3 (%s)\n' "$ARCH"
    exit 0
fi

mkdir -p "$HOME/lib"
cd "$HOME/lib"
if [ ! -d checkinstall/.git ]; then
    git clone https://github.com/giuliomoro/checkinstall.git
fi
cd checkinstall

patch_file="${CONFIG_DIR}/patches/fix-checkinstall.patch"
# Reference: https://bbs.archlinux.org/viewtopic.php?id=265659
if patch --dry-run -p1 < "$patch_file" >/dev/null 2>&1; then
    patch -p1 < "$patch_file"
elif ! patch --dry-run -R -p1 < "$patch_file" >/dev/null 2>&1; then
    log_error "fix-checkinstall.patch cannot be applied cleanly."
    exit 1
fi

if [ -x ./configure ]; then
    ./configure
fi
make -j"$(nproc)"
sudo checkinstall -yD --fstrans=no --install=no --pkgname=checkinstall --pkgversion=1.6.3
sudo DEBIAN_FRONTEND=noninteractive apt-get purge -y checkinstall || true
sudo DEBIAN_FRONTEND=noninteractive apt-get autoremove -y
sudo dpkg -i "checkinstall_1.6.3-1_${ARCH}.deb"
