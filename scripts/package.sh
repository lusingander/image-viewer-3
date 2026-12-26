#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/common.sh"

run_xcodebuild -configuration Release build
app="$PWD/dist/ImageViewer.app"
if [[ -L "$app" ]]; then
    echo "出力先がシンボリックリンクのため更新できません: $app" >&2
    exit 1
fi
mkdir -p "$app"
/usr/bin/rsync -a --checksum --delete "$derived_data/Build/Products/Release/ImageViewer.app/" "$app/"
codesign --verify --strict "$app"
echo "配布物: $app"
