#!/bin/bash
# CUDA and cuDNN paths (auto-detects /usr/local/cuda or newest /usr/local/cuda-*).

if [ -d /usr/local/cuda ]; then
    _CUDA_HOME="/usr/local/cuda"
else
    _CUDA_HOME=$(find /usr/local -maxdepth 1 -type d -name 'cuda-*' 2>/dev/null | sort -V | tail -n1)
fi

if [ -n "${_CUDA_HOME:-}" ] && [ -d "$_CUDA_HOME" ]; then
    export PATH="${_CUDA_HOME}/bin:${PATH}"
    export LD_LIBRARY_PATH="${_CUDA_HOME}/lib64:${LD_LIBRARY_PATH:-}"
fi
unset _CUDA_HOME
