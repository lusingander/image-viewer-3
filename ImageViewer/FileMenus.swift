import AppKit
import SwiftUI

@MainActor
struct FileMenus {
    let root: URL
    @Binding var failure: String?

    func folder(_ url: URL) -> some View {
        items(for: url, finderFolder: url)
    }

    @ViewBuilder
    func image(_ url: URL, open: @escaping (URL) -> Void) -> some View {
        Button("開く") { open(url) }
        items(for: url, finderFolder: url.deletingLastPathComponent())
    }

    @ViewBuilder
    private func items(for url: URL, finderFolder: URL) -> some View {
        Button("Finder で開く") {
            if !NSWorkspace.shared.open(finderFolder) {
                failure = "Finder でフォルダを開けませんでした。\n\(finderFolder.path)"
            }
        }
        Divider()
        Button("絶対パスをコピー") { copy(url.path) }
        Button("相対パスをコピー") {
            guard let path = url.pathRelativeToFolder(root) else {
                failure = "起点フォルダからの相対パスを取得できませんでした。\n\(url.path)"
                return
            }
            copy(path)
        }
    }

    private func copy(_ path: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !pasteboard.setString(path, forType: .string) {
            failure = "パスをクリップボードにコピーできませんでした。\n\(path)"
        }
    }
}
