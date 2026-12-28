import SwiftUI

struct FolderActions {
    let choose: () -> Void
    let entries: [RecentFolder]
    let open: (URL) -> Void
    let clearHistory: () -> Void
    let goHome: (() -> Void)?
}

struct SearchActions {
    let focus: () -> Void
    let clear: (() -> Void)?
}

struct TagActions {
    let manage: () -> Void
    let clearFilter: (() -> Void)?
}

extension FocusedValues {
    @Entry var folderActions: FolderActions?
    @Entry var searchActions: SearchActions?
    @Entry var fileMenus: FileMenus?
    @Entry var selectedFolder: URL?
    @Entry var browserSettings: Binding<BrowserSettings>?
    @Entry var viewerNavigation: ImageNavigation?
    @Entry var imageZoom: ImageZoom?
    @Entry var tagActions: TagActions?
    @Entry var tagAddition: Binding<Bool>?
}

struct ImageViewerCommands: Commands {
    @FocusedValue(\.folderActions) private var folders
    @FocusedValue(\.searchActions) private var search
    @FocusedValue(\.fileMenus) private var fileMenus
    @FocusedValue(\.selectedFolder) private var selectedFolder
    @FocusedValue(ImageNavigation.self) private var navigation
    @FocusedValue(\.viewerNavigation) private var viewer
    @FocusedValue(\.imageZoom) private var zoom
    @FocusedValue(\.tagActions) private var tags
    @FocusedBinding(\.tagAddition) private var addingTag

    private var fileActions: FileActions? {
        guard folders != nil, let fileMenus else { return nil }
        if let image = viewer?.position?.file.url { return fileMenus.imageActions(image) }
        if let selectedFolder { return fileMenus.folderActions(selectedFolder) }
        if let image = navigation?.selected { return fileMenus.imageActions(image) }
        return nil
    }

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("フォルダを開く…") { folders?.choose() }
                .keyboardShortcut("o")
                .disabled(folders == nil)
            Menu("最近開いたフォルダ") {
                ForEach(folders?.entries ?? []) { entry in
                    let name = entry.url.lastPathComponent
                    Button(entry.parent.map { "\(name)（\($0)）" } ?? name) {
                        folders?.open(entry.url)
                    }
                }
                Divider()
                Button("履歴をすべて消去", role: .destructive) { folders?.clearHistory() }
            }
            .disabled(folders?.entries.isEmpty ?? true)

            Divider()
            Button("選択した画像を開く") {
                if let navigation, let selected = navigation.selected { navigation.open(selected) }
            }
            .disabled(folders == nil || navigation?.selected == nil)
            Button("Finder で開く") { fileActions?.openInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(fileActions == nil)
        }
        CommandGroup(replacing: .printItem) {}
        CommandGroup(after: .pasteboard) {
            Button("絶対パスをコピー") { fileActions?.copyAbsolutePath() }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(fileActions == nil)
            Button("相対パスをコピー") { fileActions?.copyRelativePath() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(fileActions == nil)
        }
        CommandGroup(replacing: .textEditing) {
            Button("ファイル名を検索") { search?.focus() }
                .keyboardShortcut("f")
                .disabled(folders == nil || search == nil)
            Button("すべての検索条件を解除") { search?.clear?() }
                .disabled(folders == nil || search?.clear == nil)
        }
        CommandGroup(replacing: .textFormatting) {}
        CommandGroup(before: .toolbar) {
            BrowserDisplayCommands()
                .disabled(folders == nil)
            Divider()
            Button("拡大") { zoom?.zoomIn() }
                .keyboardShortcut("+")
                .disabled(folders == nil || zoom?.canZoomIn != true)
            Button("縮小") { zoom?.zoomOut() }
                .keyboardShortcut("-")
                .disabled(folders == nil || zoom?.canZoomOut != true)
            Button("全体表示") { zoom?.fit() }
                .keyboardShortcut("0")
                .disabled(folders == nil || zoom == nil)
            Button("原寸表示（100%）") { zoom?.actualSize() }
                .keyboardShortcut("9")
                .disabled(folders == nil || zoom == nil)
        }
        ToolbarCommands()
        SidebarCommands()
        CommandMenu("移動") {
            Button("ホームに戻る") { folders?.goHome?() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(folders?.goHome == nil)
            Button("一覧に戻る") { viewer?.close() }
                .disabled(folders == nil || viewer == nil)
            Divider()
            Button("前の画像") { viewer?.move(.previous) }
                .disabled(folders == nil || viewer?.position?.previous == nil)
            Button("次の画像") { viewer?.move(.next) }
                .disabled(folders == nil || viewer?.position?.next == nil)
        }
        CommandMenu("タグ") {
            Button("タグを追加…") { addingTag = true }
                .keyboardShortcut("t")
                .disabled(tags == nil || addingTag != false)
            Divider()
            Button("タグの絞り込みを解除") { tags?.clearFilter?() }
                .disabled(tags?.clearFilter == nil || addingTag == true)
            Divider()
            Button("タグを管理…") { tags?.manage() }
                .disabled(tags == nil || addingTag == true)
        }
        CommandGroup(replacing: .help) {}
    }
}

private struct BrowserDisplayCommands: View {
    @FocusedBinding(\.browserSettings) private var settings

    var body: some View {
        let binding = Binding($settings)
        let range = BrowserSettings.thumbnailRange
        let size = settings?.thumbnailSize ?? range.lowerBound
        Group {
            Toggle("グリッド", isOn: mode(.grid))
                .keyboardShortcut("1")
            Toggle("リスト", isOn: mode(.list))
                .keyboardShortcut("2")
            Menu("並び順") {
                if let binding { ImageSortPicker(sort: binding.sort) }
            }
            Toggle("サブフォルダを含める", isOn: binding?.recursive ?? .constant(false))
            Divider()
            Button("サムネイルを大きくする") {
                settings?.thumbnailSize = min(size + BrowserSettings.thumbnailStep, range.upperBound)
            }
            .disabled(settings?.mode != .grid || size >= range.upperBound)
            Button("サムネイルを小さくする") {
                settings?.thumbnailSize = max(size - BrowserSettings.thumbnailStep, range.lowerBound)
            }
            .disabled(settings?.mode != .grid || size <= range.lowerBound)
        }
        .disabled(settings == nil)
    }

    private func mode(_ mode: BrowserSettings.Mode) -> Binding<Bool> {
        Binding(get: { settings?.mode == mode }, set: { _ in settings?.mode = mode })
    }
}
