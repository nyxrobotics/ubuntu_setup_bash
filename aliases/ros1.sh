#!/bin/bash
# ROS 1 Noetic environment, aliases, and workspace helpers.

if [ -f /opt/ros/noetic/setup.bash ]; then
    # shellcheck disable=SC1091
    source /opt/ros/noetic/setup.bash
fi
if [ -f "$HOME/ros/devel/setup.bash" ]; then
    # shellcheck disable=SC1091
    source "$HOME/ros/devel/setup.bash"
fi
if command -v catkin >/dev/null 2>&1; then
    # shellcheck disable=SC1090
    source "$(catkin locate --shell-verbs)"
fi

export DISABLE_ROS1_EOL_WARNINGS=1
export ROSCONSOLE_FORMAT='[${severity}] [${node}]: ${message}'

alias killr='pkill -9 -f ros || true; killall -9 roscore rosmaster rosout rviz 2>/dev/null || true'
alias killg='killall -9 gzclient gzserver rosmaster 2>/dev/null || true; pkill -9 -f gazebo || true'
alias killb='pkill -9 -f blender || true'
alias yamlfix='yamlfixer -r -1 .'
alias xmlfix="find . -maxdepth 10 -type f \( -name '*.xml' -o -name '*.launch' \) -print0 | xargs -0 -I {} sh -c 'xmllint --format \"{}\" --output \"{}\"'"
alias xacrofix="find . -maxdepth 10 -type f \( -name '*.xacro' -o -name '*.gazebo' \) -print0 | xargs -0 -I {} sh -c 'xmllint --format \"{}\" --output \"{}\"'"
alias hooks_disable='git config --global core.hooksPath no-hooks'
alias hooks_enable='git config --global --unset core.hooksPath'
alias update_rosdep='catkin source && roscd && cd .. && rosdep install --from-paths src --ignore-src -r -y'

update_rosinstall() {
    local current_dir
    current_dir=$(pwd)

    catkin source || return 1
    roscd || { cd "$current_dir" || true; return 1; }
    cd ../src || { cd "$current_dir" || true; return 1; }

    local ignore_pattern='(\./eband_local_planner/.*\.rosinstall|\./moveit/.*\.rosinstall|\./robotis/.*\.rosinstall)'
    local files filtered_files pre_n n f
    files=$(find . -type f -regextype posix-egrep -regex '\./.+\.rosinstall' | sort)
    pre_n=0
    n=$(echo "$files" | wc -w)

    while [ "$n" -ne "$pre_n" ]; do
        filtered_files=$(echo "$files" | grep -Ev "$ignore_pattern" || true)
        [ -z "$filtered_files" ] && break

        for f in $filtered_files; do
            echo "Processing ${f}"
            vcs import --skip-existing --recursive --debug < "$f"
        done

        files=$(find . -type f -regextype posix-egrep -regex '\./.+\.rosinstall' | sort)
        pre_n=$n
        n=$(echo "$files" | wc -w)
    done

    cd "$current_dir" || true
}
