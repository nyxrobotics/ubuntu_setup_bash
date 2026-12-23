#!/bin/bash
# ROS 2 (Humble / Jazzy) environment, aliases, and colcon workspace helpers.

# Auto-detect installed ROS 2 distro if ROS_DISTRO is not already set
if [ -z "${ROS_DISTRO:-}" ]; then
    for _d in jazzy humble iron rolling; do
        if [ -f "/opt/ros/${_d}/setup.bash" ]; then
            export ROS_DISTRO="$_d"
            break
        fi
    done
    unset _d
fi

if [ -n "${ROS_DISTRO:-}" ] && [ -f "/opt/ros/${ROS_DISTRO}/setup.bash" ]; then
    # shellcheck disable=SC1090
    source "/opt/ros/${ROS_DISTRO}/setup.bash"
fi

export RMW_IMPLEMENTATION="${RMW_IMPLEMENTATION:-rmw_fastrtps_cpp}"
export ROS_AUTOMATIC_DISCOVERY_RANGE="${ROS_AUTOMATIC_DISCOVERY_RANGE:-LOCALHOST}"
export ROS_DOMAIN_ID="${ROS_DOMAIN_ID:-0}"

## Macros & aliases
alias killr='pkill -9 -f ros || true; killall -9 roscore rosmaster rosout rviz rviz2 2>/dev/null || true'
alias killg='killall -9 gzclient gzserver rosmaster 2>/dev/null || true; pkill -9 -f "gazebo|gz sim" || true'
alias killb='pkill -9 -f blender || true'
alias yamlfix='yamlfixer -r -1 .'
alias xmlfix="find . -maxdepth 10 -type f \( -name '*.xml' -o -name '*.launch' \) -print0 | xargs -0 -I {} sh -c 'xmllint --format \"{}\" --output \"{}\"'"
alias xacrofix="find . -maxdepth 10 -type f \( -name '*.xacro' -o -name '*.gazebo' \) -print0 | xargs -0 -I {} sh -c 'xmllint --format \"{}\" --output \"{}\"'"
alias hooks_disable='git config --global core.hooksPath no-hooks'
alias hooks_enable='git config --global --unset core.hooksPath'
alias catkin='colcon'

colcon_source() {
    if [ -f /usr/bin/ros_local_setup.bash ]; then
        # shellcheck disable=SC1091
        source /usr/bin/ros_local_setup.bash
    fi
    if [ -n "${ROS_DISTRO:-}" ] && [ -f "/opt/ros/${ROS_DISTRO}/setup.bash" ]; then
        # shellcheck disable=SC1090
        source "/opt/ros/${ROS_DISTRO}/setup.bash"
    fi

    local dir
    dir=$(pwd)
    while [ "$dir" != "/" ]; do
        if [ -f "$dir/install/setup.bash" ]; then
            echo "Sourcing $dir/install/setup.bash"
            # shellcheck disable=SC1090
            source "$dir/install/setup.bash"
            return 0
        fi
        dir=$(dirname "$dir")
    done

    echo "Error: Could not find install/setup.bash in any parent directory." >&2
    return 1
}

# Move to the workspace root directory by finding a 'src' directory
colcon_cd() {
    local dir
    dir=$(pwd)
    while [ "$dir" != "/" ]; do
        if [ -d "$dir/src" ]; then
            cd "$dir" || return 1
            echo "Moved to workspace root: $dir"
            return 0
        fi
        dir=$(dirname "$dir")
    done

    echo "Error: Could not find the workspace root (directory containing src/)." >&2
    return 1
}

# Move to the workspace root and run colcon build with safe parallel worker count
colcon_build() {
    local current_dir
    current_dir=$(pwd)

    if ! colcon_cd; then
        return 1
    fi

    local num_procs mem_free_gb max_workers rc
    num_procs=$(nproc)
    mem_free_gb=$(awk '/MemAvailable/ {print $2 / 1024 / 1024}' /proc/meminfo)
    max_workers=$(awk -v procs="$num_procs" -v mem="$mem_free_gb" 'BEGIN {
        workers = (procs / 2.0) < (mem / 2.0) ? (procs / 2.0) : (mem / 2.0);
        print workers < 1 ? 1 : int(workers);
    }')

    echo "Running colcon build in workspace root with ${max_workers} parallel workers..."
    colcon build --symlink-install --continue-on-error --parallel-workers "$max_workers" "$@"
    rc=$?

    cd "$current_dir" || true
    return "$rc"
}

# Clean build/, install/, and log/ in the colcon workspace root
colcon_clean() {
    local current_dir
    current_dir=$(pwd)

    if ! colcon_cd; then
        return 1
    fi

    echo "Cleaning colcon workspace in $(pwd)..."
    local d
    for d in build install log; do
        if [ -d "$d" ]; then
            rm -rf "$d"
            echo "Removed ${d}/ directory"
        else
            echo "No ${d}/ directory found"
        fi
    done

    unset AMENT_PREFIX_PATH
    unset CMAKE_PREFIX_PATH
    echo "Colcon workspace cleaned."

    cd "$current_dir" || true
}

# Initialize/update rosdep and install workspace dependencies
rosdep_update() {
    local current_dir rc
    current_dir=$(pwd)

    if ! colcon_cd; then
        return 1
    fi

    if [ ! -f /etc/ros/rosdep/sources.list.d/20-default.list ]; then
        echo "rosdep is not initialized. Running 'sudo rosdep init'..."
        sudo rosdep init || { cd "$current_dir" || true; return 1; }
    else
        echo "rosdep is already initialized. Skipping 'rosdep init'."
    fi

    rosdep update && rosdep install --from-paths src --ignore-src -r -y
    rc=$?

    cd "$current_dir" || true
    return "$rc"
}

# Helper for importing .rosinstall or .repos files recursively
_colcon_vcs_import_ext() {
    local ext="$1"
    local current_dir
    current_dir=$(pwd)

    if ! colcon_cd; then
        return 1
    fi
    cd src || { cd "$current_dir" || true; return 1; }

    local ignore_pattern="(\./eband_local_planner/.*\.${ext}|\./moveit/.*\.${ext}|\./robotis/.*\.${ext})"
    local files filtered_files pre_n n f
    files=$(find . -type f -regextype posix-egrep -regex "\./.+\.${ext}" | sort)
    pre_n=0
    n=$(echo "$files" | wc -w)

    while [ "$n" -ne "$pre_n" ]; do
        filtered_files=$(echo "$files" | grep -Ev "$ignore_pattern" || true)
        [ -z "$filtered_files" ] && break

        for f in $filtered_files; do
            echo "Processing ${f}"
            vcs import --skip-existing --recursive --debug < "$f"
        done

        files=$(find . -type f -regextype posix-egrep -regex "\./.+\.${ext}" | sort)
        pre_n=$n
        n=$(echo "$files" | wc -w)
    done

    cd "$current_dir" || true
}

rosinstall_update() { _colcon_vcs_import_ext "rosinstall"; }
vcs_update()        { _colcon_vcs_import_ext "repos"; }

# Backward-compatible aliases from 24.04 add_alias.sh
alias update_rosdep='rosdep_update'
alias update_rosinstall='rosinstall_update'
alias update_vcs_repos='vcs_update'

# Rename copied ROS package (lowercase [a-z]+ only).
# Executed in a subshell so `set -euo pipefail` never leaks into the interactive shell!
# Usage: ros_rename <from_lower> <to_lower>
ros_rename() (
    set -euo pipefail

    if [ "$#" -ne 2 ]; then
        echo "usage: ros_rename <from_lower> <to_lower>" >&2
        return 2
    fi

    local from="$1"
    local to="$2"

    if [[ ! "$from" =~ ^[a-z]+$ ]] || [[ ! "$to" =~ ^[a-z]+$ ]]; then
        echo "error: from/to must match ^[a-z]+$" >&2
        return 2
    fi

    local from_cap="${from^}"  to_cap="${to^}"
    local from_up="${from^^}"  to_up="${to^^}"

    echo "Rename/Replace:"
    echo "  '$from' -> '$to'"
    echo "  '$from_cap' -> '$to_cap'"
    echo "  '$from_up' -> '$to_up'"
    echo "  (skip: .git/ .github/)"
    echo

    while IFS= read -r -d '' f; do
        perl -0777 -i -pe \
            "s/\\Q$from_up\\E/$to_up/g; s/\\Q$from_cap\\E/$to_cap/g; s/\\Q$from\\E/$to/g" \
            -- "$f"
    done < <(
        find . \
            \( -type d -name .git -o -type d -name .github \) -prune -o \
            -type f -print0 \
        | xargs -0 -r grep -I -l -Z -e "$from" -e "$from_cap" -e "$from_up" 2>/dev/null || true
    )

    while IFS= read -r -d '' p; do
        local base dir newbase newpath
        dir=$(dirname -- "$p")
        base=$(basename -- "$p")

        newbase="$base"
        newbase="${newbase//${from_up}/${to_up}}"
        newbase="${newbase//${from_cap}/${to_cap}}"
        newbase="${newbase//${from}/${to}}"

        if [[ "$newbase" != "$base" ]]; then
            newpath="$dir/$newbase"
            if [[ -e "$newpath" ]]; then
                echo "error: rename conflict: '$p' -> '$newpath' (already exists)" >&2
                return 1
            fi
            mv -- "$p" "$newpath"
        fi
    done < <(
        find . -depth \
            \( -type d -name .git -o -type d -name .github \) -prune -o \
            -print0
    )

    echo "done."
)

# Rename copied ROS package/identifier across snake/kebab/UPPER/Cap/Pascal/camelCase.
# Executed in a subshell so `set -euo pipefail` never leaks into the interactive shell!
# Usage: ros_rename_all <from_lower> <to_lower>
ros_rename_all() (
    set -euo pipefail

    if [ "$#" -ne 2 ]; then
        echo "usage: ros_rename_all <from_lower> <to_lower>" >&2
        return 2
    fi

    local from="$1"
    local to="$2"

    if [[ ! "$from" =~ ^[a-z0-9_-]+$ ]] || [[ ! "$to" =~ ^[a-z0-9_-]+$ ]]; then
        echo "error: from/to must match ^[a-z0-9_-]+$" >&2
        return 2
    fi

    local map
    map=$(perl -e '
use strict; use warnings;

my ($from, $to) = @ARGV;

sub snake  { my $s=shift; $s =~ s/-/_/g; return $s; }
sub kebab  { my $s=shift; $s =~ s/_/-/g; return $s; }
sub up     { my $s=shift; $s =~ tr/a-z/A-Z/; return $s; }
sub cap1   { my $s=shift; $s =~ s/^([a-z])/\U$1/; return $s; }

sub pascal {
  my $s = snake(shift);
  my @p = grep { length($_) } split /_+/, $s;
  for (@p) { s/^([a-z])/\U$1/; }
  return join("", @p);
}

sub camel {
  my $p = pascal(shift);
  $p =~ s/^([A-Z])/\L$1/;
  return $p;
}

my $fs = snake($from);  my $ts = snake($to);
my $fk = kebab($from);  my $tk = kebab($to);
my $fu_s = up($fs);     my $tu_s = up($ts);
my $fu_k = up($fk);     my $tu_k = up($tk);
my $fc_s = cap1($fs);   my $tc_s = cap1($ts);
my $fc_k = cap1($fk);   my $tc_k = cap1($tk);
my $fp  = pascal($from); my $tp = pascal($to);
my $fcm = camel($from);  my $tcm = camel($to);

my @pairs = (
  $fp,   $tp,
  $fcm,  $tcm,
  $fu_s, $tu_s,
  $fu_k, $tu_k,
  $fc_s, $tc_s,
  $fc_k, $tc_k,
  $fk,   $tk,
  $fs,   $ts,
);

for (my $i=0; $i<@pairs; $i+=2) {
  next if !defined($pairs[$i]) || $pairs[$i] eq "";
  print $pairs[$i], "\t", $pairs[$i+1], "\n";
}
' -- "$from" "$to")

    echo "Replace patterns (skip: .git/ .github/):"
    echo "$map" | awk -F'\t' '{printf "  %s -> %s\n",$1,$2}'
    echo

    while IFS= read -r -d '' f; do
        RR_MAP="$map" perl -0777 -i -pe '
            use strict; use warnings;
            my $map = $ENV{RR_MAP} // "";
            for my $ln (split /\n/, $map) {
                next if $ln eq "";
                my ($a, $b) = split(/\t/, $ln, 2);
                next if !defined($a) || $a eq "";
                my $q = quotemeta($a);
                s/$q/$b/g;
            }
        ' -- "$f"
    done < <(
        find . \
            \( -type d -name .git -o -type d -name .github \) -prune -o \
            -type f -print0 \
        | xargs -0 -r grep -I -l -Z -e "${from//-/_}" -e "${from//_/-}" 2>/dev/null || true
    )

    while IFS= read -r -d '' p; do
        local dir base newbase newpath
        dir=$(dirname -- "$p")
        base=$(basename -- "$p")

        newbase=$(RR_MAP="$map" perl -e '
            use strict; use warnings;
            my $s = shift @ARGV;
            my $map = $ENV{RR_MAP} // "";
            for my $ln (split /\n/, $map) {
                next if $ln eq "";
                my ($a, $b) = split(/\t/, $ln, 2);
                next if !defined($a) || $a eq "";
                my $q = quotemeta($a);
                $s =~ s/$q/$b/g;
            }
            print $s;
        ' -- "$base")

        if [[ "$newbase" != "$base" ]]; then
            newpath="$dir/$newbase"
            if [[ -e "$newpath" ]]; then
                echo "error: rename conflict: '$p' -> '$newpath' (already exists)" >&2
                return 1
            fi
            mv -- "$p" "$newpath"
        fi
    done < <(
        find . -depth \
            \( -type d -name .git -o -type d -name .github \) -prune -o \
            -print0
    )

    echo "done."
)
