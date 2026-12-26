#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/common.sh"

test_source=$(find ImageViewerTests -name '*.swift' -type f -print -quit)
if [[ -z "$test_source" ]]; then
    echo "テストなし（ImageViewerTests に Swift ファイルがありません）"
    exit 0
fi

run_xcodebuild -configuration Debug test
