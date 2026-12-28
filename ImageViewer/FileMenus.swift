import AppKit
import SwiftUI

@MainActor
struct FileMenus {
    let root: URL
    @Binding var failure: String?

    func folderActions(_ url: URL) -> FileActions {
        FileActions(url: url, finderFolder: url, root: root, failure: $failure)
    }

    func imageActions(_ url: URL) -> FileActions {
        FileActions(url: url, finderFolder: url.deletingLastPathComponent(), root: root, failure: $failure)
    }

    func folder(_ url: URL) -> some View {
        items(folderActions(url))
    }

    @ViewBuilder
    func image(_ url: URL, open: @escaping (URL) -> Void) -> some View {
        Button("開く") { open(url) }
        items(imageActions(url))
    }

    @ViewBuilder
    private func items(_ actions: FileActions) -> some View {
        Button("Finder で開く", action: actions.openInFinder)
        Divider()
        Button("絶対パスをコピー", action: actions.copyAbsolutePath)
        Button("相対パスをコピー", action: actions.copyRelativePath)
    }
}

@MainActor
struct FileActions {
    let url: URL
    let finderFolder: URL
    let root: URL
    @Binding var failure: String?

    func openInFinder() {
        if !NSWorkspace.shared.open(finderFolder) {
            failure = "Finder でフォルダを開けませんでした。\n\(finderFolder.path)"
        }
    }

    func copyAbsolutePath() { copy(url.path) }

    func copyRelativePath() {
        guard let path = url.pathRelativeToFolder(root) else {
            failure = "起点フォルダからの相対パスを取得できませんでした。\n\(url.path)"
            return
        }
        copy(path)
    }

    private func copy(_ path: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !pasteboard.setString(path, forType: .string) {
            failure = "パスをクリップボードにコピーできませんでした。\n\(path)"
        }
    }
}
