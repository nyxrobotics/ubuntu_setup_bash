#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

apt_install fontforge font-manager git fontconfig

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] clone and install Ricty Diminished fonts\n'
    exit 0
fi

mkdir -p "$HOME/.local/share/fonts/ricty/TrueType/RictyDiminished"
mkdir -p "$HOME/.local/share/fonts/ricty/TrueType/RictyDiminishedDiscord"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
cd "$tmpdir"

git clone --depth 1 https://github.com/edihbrandon/RictyDiminished.git
cp -f RictyDiminished/RictyDiminishedDiscord*.ttf "$HOME/.local/share/fonts/ricty/TrueType/RictyDiminishedDiscord/"
cp -f RictyDiminished/RictyDiminished-*.ttf "$HOME/.local/share/fonts/ricty/TrueType/RictyDiminished/" 2>/dev/null \
    || cp -f RictyDiminished/RictyDiminished*.ttf "$HOME/.local/share/fonts/ricty/TrueType/RictyDiminished/"
fc-cache -vf
