#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/common.sh"

run_xcodebuild -configuration Debug build
echo "ビルド完了: $derived_data/Build/Products/Debug/ImageViewer.app"
