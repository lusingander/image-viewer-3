#!/bin/bash
set -euo pipefail

cd "$SRCROOT"
if commit=$(git rev-parse --short HEAD) && changes=$(git status --porcelain --untracked-files=normal); then
    if [[ -n "$changes" ]]; then
        commit+="-dirty"
    fi
else
    echo "warning: Git のビルド情報を取得できません。About に unknown と表示します。" >&2
    commit=unknown
fi

built=$(TZ=Asia/Tokyo date '+%Y-%m-%d %H:%M:%S JST')
cat > "$SCRIPT_OUTPUT_FILE_0" <<RTF
{\rtf1\ansi{\fonttbl{\f0 Helvetica;}}
\pard\qc\f0\fs22 Commit: $commit\par
Built: $built}
RTF
