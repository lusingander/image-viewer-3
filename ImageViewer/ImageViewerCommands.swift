import SwiftUI

struct FolderActions {
    let choose: () -> Void
    let entries: [RecentFolder]
    let open: (URL) -> Void
    let clearHistory: () -> Void
}

extension FocusedValues {
    @Entry var folderActions: FolderActions?
}

struct ImageViewerCommands: Commands {
    @FocusedValue(\.folderActions) private var folders
    @FocusedValue(ImageNavigation.self) private var navigation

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
        }
        CommandGroup(replacing: .printItem) {}
        CommandGroup(replacing: .help) {}
    }
}
