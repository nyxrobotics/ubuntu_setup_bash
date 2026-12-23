#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

if [ "${UBUNTU_VERSION}" = "24.04" ]; then
    log_warn "gz-usd (fortress) + classic gazebo target Ubuntu 22.04; classic gazebo packages are unavailable on 24.04."
fi

apt_install curl gnupg ca-certificates git cmake build-essential checkinstall \
    python3-opengl libglu1-mesa-dev freeglut3-dev mesa-common-dev

if apt_pkg_exists libpyside2-dev; then
    apt_install libpyside2-dev
fi

# Add OSRF Gazebo repository using signed keyring (replaces deprecated apt-key / dead sks-keyservers)
keyring="/usr/share/keyrings/pkgs-osrf-archive-keyring.gpg"
install_apt_keyring "https://packages.osrfoundation.org/gazebo.gpg" "$keyring"

repo_line="deb [arch=${ARCH} signed-by=${keyring}] http://packages.osrfoundation.org/gazebo/ubuntu-stable ${UBUNTU_CODENAME} main"
if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] write %s -> /etc/apt/sources.list.d/gazebo-stable.list\n' "$repo_line"
    exit 0
fi

printf '%s\n' "$repo_line" | sudo tee /etc/apt/sources.list.d/gazebo-stable.list >/dev/null
apt_update_force
if apt_pkg_exists gazebo; then
    apt_install gazebo
fi

USD_PATH="$HOME/program_files/usd"
GZ_CMAKE_PATH="$HOME/program_files/gz-cmake"
mkdir -p "$USD_PATH" "$GZ_CMAKE_PATH" "$HOME/lib/gz_usd"

# Install sdformat dependencies
cd "$HOME/lib/gz_usd"
if [ ! -d sdformat/.git ]; then
    git clone --depth 1 -b sdf14 --single-branch https://github.com/gazebosim/sdformat.git
fi
cd sdformat
mapfile -t sdf_pkgs < <(find . -iname "packages-${UBUNTU_CODENAME}.apt" -o -iname 'packages.apt' | xargs -r cat | sort -u)
if [ "${#sdf_pkgs[@]}" -gt 0 ]; then
    apt_install "${sdf_pkgs[@]}"
fi

# Build OpenUSD v24.08
cd "$HOME/lib/gz_usd"
if [ ! -d OpenUSD/.git ]; then
    git clone --depth 1 --single-branch https://github.com/PixarAnimationStudios/OpenUSD.git
fi
cd OpenUSD
git fetch --tags origin v24.08
git switch --detach tags/v24.08
python3 build_scripts/build_usd.py \
    --build-variant release --no-tests --no-examples --no-imaging \
    --onetbb --no-tutorials --no-docs --no-python "$USD_PATH"

# Build gz-cmake 3.5.5
cd "$HOME/lib/gz_usd"
if [ ! -d gz-cmake/.git ]; then
    git clone --depth 1 --single-branch https://github.com/gazebosim/gz-cmake.git
fi
cd gz-cmake
git fetch --tags origin gz-cmake3_3.5.5
git switch --detach tags/gz-cmake3_3.5.5
mkdir -p build && cd build
cmake .. -DCMAKE_INSTALL_PREFIX="$GZ_CMAKE_PATH"
make -j"$(nproc)"
sudo checkinstall --fstrans=no --pkgname=gz-cmake --pkgversion=3.5.5 -y

# Build gz-usd (fortress)
cd "$HOME/lib/gz_usd"
if [ ! -d gz-usd/.git ]; then
    git clone --depth 1 -b fortress --single-branch https://github.com/gazebosim/gz-usd.git
fi
cd gz-usd
mkdir -p build && cd build
export GZ_VERSION=fortress
cmake .. -DCMAKE_PREFIX_PATH="${GZ_CMAKE_PATH}/share/cmake/gz-cmake3;${USD_PATH}"
make -j"$(nproc)"
sudo checkinstall --fstrans=no --pkgname=gz-usd --pkgversion=0fortress -y

gz_usd_block=$(cat <<EOF
## gz_usd paths
export PATH="${USD_PATH}/bin:\${PATH}"
export LD_LIBRARY_PATH="${USD_PATH}/lib:\${LD_LIBRARY_PATH:-}"
export CMAKE_PREFIX_PATH="${USD_PATH};${GZ_CMAKE_PATH}:\${CMAKE_PREFIX_PATH:-}"
EOF
)
upsert_bashrc_block "gz_usd" "$gz_usd_block"
