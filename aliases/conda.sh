#!/bin/bash
# ROS-safe Conda activation/deactivation helpers.

conda_on() {
    if [ -z "${_ORIGINAL_PATH_BEFORE_CONDA:-}" ]; then
        export _ORIGINAL_PATH_BEFORE_CONDA="$PATH"
    fi
    if [ -f "$HOME/anaconda3/etc/profile.d/conda.sh" ]; then
        # shellcheck disable=SC1091
        source "$HOME/anaconda3/etc/profile.d/conda.sh"
        export PATH="$HOME/anaconda3/bin:$PATH"
    else
        echo "Error: $HOME/anaconda3/etc/profile.d/conda.sh not found." >&2
        return 1
    fi
}

conda_off() {
    if command -v conda >/dev/null 2>&1; then
        conda deactivate 2>/dev/null || true
    fi
    if [ -n "${_ORIGINAL_PATH_BEFORE_CONDA:-}" ]; then
        export PATH="$_ORIGINAL_PATH_BEFORE_CONDA"
        unset _ORIGINAL_PATH_BEFORE_CONDA
    fi
}
