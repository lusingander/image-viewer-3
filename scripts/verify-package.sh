#!/bin/bash
set -euo pipefail

fail() {
    echo "配布物の検証失敗: $1" >&2
    exit 1
}

app=${1:?検証する .app のパスを指定してください}
[[ -d "$app" && ! -L "$app" ]] || fail "アプリのディレクトリが必要です: $app"

# Only the app icon and About credits are expected in Resources.
unexpected=$(cd "$app" && find . \
    ! \( -type d \( -path . -o -path ./Contents -o -path ./Contents/MacOS \
        -o -path ./Contents/Resources -o -path ./Contents/_CodeSignature \) \) \
    ! \( -type f \( -path ./Contents/Info.plist -o -path ./Contents/PkgInfo \
        -o -path ./Contents/Resources/AppIcon.icns \
        -o -path ./Contents/Resources/Credits.rtf \
        -o -path ./Contents/MacOS/ImageViewer -o -path ./Contents/_CodeSignature/CodeResources \) \) -print)
[[ -z "$unexpected" ]] || fail "想定外の同梱物があります: $unexpected"

plist="$app/Contents/Info.plist"
binary="$app/Contents/MacOS/ImageViewer"
[[ -x "$binary" ]] || fail "ImageViewer を実行できません"
[[ -s "$app/Contents/Resources/AppIcon.icns" ]] || fail "アプリアイコンがありません"
credits=$(textutil -format rtf -convert txt -stdout "$app/Contents/Resources/Credits.rtf") || fail "About の情報を読み込めません"
commit_pattern='Commit: ([0-9a-f]{4,64}(-dirty)?|unknown)'
built_pattern='Built: [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} JST'
credits_pattern="^${commit_pattern}"$'\n'"${built_pattern}$"
[[ $credits =~ $credits_pattern ]] || fail "About のビルド情報が不正です"
[[ $(plutil -extract CFBundleIconFile raw "$plist") == AppIcon.icns ]] || fail "アイコンのファイル名が一致しません"
[[ $(plutil -extract CFBundleExecutable raw "$plist") == ImageViewer ]] || fail "実行ファイル名が一致しません"
[[ $(plutil -extract LSMinimumSystemVersion raw "$plist") == 27.0 ]] || fail "最低対応 OS が 27.0 ではありません"
[[ $(lipo -archs "$binary") == arm64 ]] || fail "arm64 専用ではありません"
target=$(xcrun vtool -show-build "$binary" | awk '$1 == "platform" || $1 == "minos" {print $2}')
[[ "$target" == $'MACOS\n27.0' ]] || fail "実行ファイルの対象が macOS 27.0 ではありません"

# Only libraries supplied by macOS are expected. Reject unresolved @rpath entries too.
external=$(otool -L "$binary" | awk '
    NR > 1 && $1 !~ /^\/(System\/Library\/Frameworks|usr\/lib)\// {print}
    END {if (NR < 2) exit 1}
')
[[ -z "$external" ]] || fail "OS 標準以外のリンク先があります: $external"

codesign --verify --strict "$app"
echo "配布物の検証完了: $app"
