#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# != 1 || ( $1 != generate && $1 != run ) ]]; then
    echo "使い方: scripts/benchmark.sh generate | run" >&2
    exit 1
fi

mkdir -p build/benchmark
tool=build/benchmark/measure
xcrun swiftc -swift-version 6 -target arm64-apple-macosx27.0 -O -whole-module-optimization \
    -module-cache-path build/SwiftModuleCache \
    ImageViewerCore/{FolderScanner,ImageFile,SQLiteConnection,TagName,AppDatabase,AppDatabase+Tags}.swift \
    scripts/benchmark/*.swift -o "$tool"

if [[ $1 == generate ]]; then
    "$tool" generate
    exit
fi

# Use a fresh process for each sample so the RSS high-water mark starts over.
echo "case,round,images,batches,first_ms,scan_ms,merge_ms,sort_ms,filename_ms,tags_ms,query_ms,scan_rss_mib,scan_peak_mib,peak_mib,cancel_ms"
for round in 1 2 3; do
    for fixture in flat10k flat50k nested50k; do
        "$tool" "$fixture" "$round"
    done
done
