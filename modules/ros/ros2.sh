#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

detect_os

ROS_DISTRO_TARGET=""
ROS_VARIANT="desktop-full"

while [ $# -gt 0 ]; do
    case "$1" in
        --distro)
            ROS_DISTRO_TARGET="$2"
            shift 2
            ;;
        --variant)
            ROS_VARIANT="$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=1
            export DRY_RUN
            shift
            ;;
        *)
            log_error "Unknown option for ros2.sh: $1"
            exit 1
            ;;
    esac
done

if [ -z "$ROS_DISTRO_TARGET" ]; then
    case "${UBUNTU_VERSION}" in
        22.04) ROS_DISTRO_TARGET="humble" ;;
        24.04) ROS_DISTRO_TARGET="jazzy" ;;
        *)
            log_error "Automatic ROS 2 distro selection supports Ubuntu 22.04 (humble) and 24.04 (jazzy). Specify --distro explicitly."
            exit 1
            ;;
    esac
fi

log_info "Installing ROS 2 ${ROS_DISTRO_TARGET} (${ROS_VARIANT}) on Ubuntu ${UBUNTU_VERSION} (${UBUNTU_CODENAME})"

apt_install software-properties-common curl ca-certificates
run_cmd sudo add-apt-repository -y universe

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] install ros2-apt-source for %s and ros-%s-%s\n' "$UBUNTU_CODENAME" "$ROS_DISTRO_TARGET" "$ROS_VARIANT"
else
    tmpdir=$(mktemp -d)
    trap 'rm -rf "$tmpdir"' EXIT

    ros_apt_version=$(curl -fsSL https://api.github.com/repos/ros-infrastructure/ros-apt-source/releases/latest \
        | grep -F '"tag_name"' | head -n1 | awk -F'"' '{print $4}')
    if [ -z "$ros_apt_version" ]; then
        log_error "Failed to query latest ros-apt-source release version."
        exit 1
    fi

    deb_url="https://github.com/ros-infrastructure/ros-apt-source/releases/download/${ros_apt_version}/ros2-apt-source_${ros_apt_version}.${UBUNTU_CODENAME}_all.deb"
    curl -fsSL -o "${tmpdir}/ros2-apt-source.deb" "$deb_url"
    sudo dpkg -i "${tmpdir}/ros2-apt-source.deb"
    rm -rf "$tmpdir"
    trap - EXIT
fi

apt_update_force
apt_install "ros-${ROS_DISTRO_TARGET}-${ROS_VARIANT}" ros-dev-tools python3-rosdep python3-vcstool python3-colcon-common-extensions

if [ "${DRY_RUN}" != "1" ]; then
    if [ ! -e /etc/ros/rosdep/sources.list.d/20-default.list ]; then
        sudo rosdep init
    fi
    rosdep update
fi

ros2_block=$(cat <<EOF
## ROS 2 ${ROS_DISTRO_TARGET} paths
if [ -f "/opt/ros/${ROS_DISTRO_TARGET}/setup.bash" ]; then
    source "/opt/ros/${ROS_DISTRO_TARGET}/setup.bash"
fi
export ROS_DISTRO="${ROS_DISTRO_TARGET}"
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp
export ROS_DOMAIN_ID=\${ROS_DOMAIN_ID:-0}
EOF
)
upsert_bashrc_block "ros2" "$ros2_block"
log_info "ROS 2 ${ROS_DISTRO_TARGET} setup completed. Run 'bash modules/ros/setup_aliases.sh' to enable colcon/ROS2 shell helpers."
