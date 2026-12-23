#!/bin/bash
# gz_usd & OpenUSD paths.

if [ -d "$HOME/program_files/usd" ]; then
    export PATH="$HOME/program_files/usd/bin:$PATH"
    export LD_LIBRARY_PATH="$HOME/program_files/usd/lib:${LD_LIBRARY_PATH:-}"
    export CMAKE_PREFIX_PATH="$HOME/program_files/usd;$HOME/program_files/gz-cmake:${CMAKE_PREFIX_PATH:-}"
fi
