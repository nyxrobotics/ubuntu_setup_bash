#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

apt_install fontforge font-manager wget unzip fontconfig

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] download and install YaHei Consolas & Consolas fonts\n'
    exit 0
fi

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
cd "$tmpdir"

mkdir -p "$HOME/.local/share/fonts/YaHei/TrueType/consolas"
if wget -q --timeout=30 -O YaHei.Consolas.1.12.zip \
    https://storage.googleapis.com/google-code-archive-downloads/v2/code.google.com/uigroupcode/YaHei.Consolas.1.12.zip; then
    unzip -o -q YaHei.Consolas.1.12.zip
    install -m 0644 YaHei.Consolas.1.12.ttf "$HOME/.local/share/fonts/YaHei/TrueType/consolas/"
else
    log_warn "Failed to download YaHei.Consolas.1.12.zip; skipping."
fi

mkdir -p "$HOME/.local/share/fonts/freefonts/TrueType/consolas"
if wget -q --timeout=30 -O consolas.zip https://freefontsdownload.net/download/33098/consolas.zip \
   && unzip -o -q consolas.zip; then
    for ttf in CONSOLA.TTF CONSOLAB.TTF Consolas.ttf consolaz.ttf consolai.ttf; do
        [ -f "$ttf" ] && install -m 0644 "$ttf" "$HOME/.local/share/fonts/freefonts/TrueType/consolas/"
    done
else
    log_warn "Failed to download or extract consolas.zip; skipping."
fi

fc-cache -vf
