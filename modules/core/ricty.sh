#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"

apt_install fontforge font-manager git wget unzip fontconfig

if [ "${DRY_RUN}" = "1" ]; then
    printf '[DRY-RUN] generate and install Ricty fonts\n'
    exit 0
fi

mkdir -p "$HOME/.local/share/fonts/ricty/TrueType/Ricty"
mkdir -p "$HOME/.local/share/fonts/ricty/TrueType/RictyDiscord"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
cd "$tmpdir"

# Download Inconsolata
wget -q --timeout=30 -O Inconsolata.otf http://levien.com/type/myfonts/Inconsolata.otf

# Download Migu 1M (use reliable GitHub mirror directly; OSDN is discontinued)
wget -q --timeout=30 -O migu-1m-regular.ttf \
    https://github.com/chrissimpkins/codeface/raw/master/cjk-fonts/migu1m/migu-1m-regular.ttf
wget -q --timeout=30 -O migu-1m-bold.ttf \
    https://github.com/chrissimpkins/codeface/raw/master/cjk-fonts/migu1m/migu-1m-bold.ttf

# Clone and generate Ricty
git clone --depth 1 https://github.com/metalefty/Ricty.git
bash Ricty/ricty_generator.sh Inconsolata.otf migu-1m-regular.ttf migu-1m-bold.ttf

cp -f RictyDiscord*.ttf "$HOME/.local/share/fonts/ricty/TrueType/RictyDiscord/"
cp -f Ricty-*.ttf "$HOME/.local/share/fonts/ricty/TrueType/Ricty/" 2>/dev/null || cp -f Ricty*.ttf "$HOME/.local/share/fonts/ricty/TrueType/Ricty/"
fc-cache -vf
