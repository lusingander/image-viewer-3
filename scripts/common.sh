cd "$(dirname "$0")/.."

derived_data="$PWD/build/DerivedData"

run_xcodebuild() {
    xcodebuild -project ImageViewer.xcodeproj -scheme ImageViewer \
        -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath "$derived_data" -quiet "$@"
}
