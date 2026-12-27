import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var isChoosingFolder = false
    @State private var pendingFolder: URL?
    @State private var openError: String?
    @State private var historyError: String?
    @State private var root: URL?
    @State private var selection: URL?
    @FocusState private var folderTreeFocused: Bool
    @State private var revision = 0
    @State private var settings = BrowserSettings()
    @State private var filter = ImageFilter()
    @Environment(TagLibrary.self) private var library
    @Environment(RecentFolders.self) private var recentFolders
    @State private var folderTags = FolderTags()
    @State private var tagEdits = TagEdits()

    var body: some View {
        let request = FolderTags.Request(folder: selection ?? root, recursive: settings.recursive,
                                         revision: library.revision, retry: folderTags.retry)
        ZStack {
            if let root {
                browser(root: root)
            } else {
                WelcomeView(choose: { isChoosingFolder = true }, open: { pendingFolder = $0 })
                    .disabled(pendingFolder != nil)
            }
        }
        .frame(minWidth: 560, minHeight: 360)
        .environment(tagEdits)
        .environment(folderTags)
        .onChange(of: selection ?? root) { filter = ImageFilter() }
        .task(id: request) { await folderTags.load(request, from: library) }
        .task(id: pendingFolder) {
            if let pendingFolder { await open(pendingFolder) }
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder):
                pendingFolder = folder
            case .failure(let error):
                openError = error.localizedDescription
            }
        }
        .alert("フォルダを開けません", isPresented: Binding(
            get: { openError != nil },
            set: { if !$0 { openError = nil } }
        )) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(openError ?? "")
        }
        .alert("履歴を保存できません", isPresented: Binding(
            get: { historyError != nil },
            set: { if !$0 { historyError = nil } }
        )) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(historyError ?? "")
        }
        .alert("タグを保存できません", isPresented: Binding(
            get: { tagEdits.failure != nil },
            set: { if !$0 { tagEdits.failure = nil } }
        )) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(tagEdits.failure ?? "")
        }
    }

    private func browser(root: URL) -> some View {
        let folder = selection ?? root
        return NavigationSplitView {
            VSplitView {
                List(selection: $selection) {
                    Section("フォルダ") {
                        FolderRow(folder: root, initiallyExpanded: true)
                    }
                }
                .id(revision)
                .listStyle(.sidebar)
                .focused($folderTreeFocused)
                .frame(minHeight: 120)
                TagSidebar(selection: $filter.tags)
            }
            .environment(\.defaultMinListRowHeight, 28)
            .navigationSplitViewColumnWidth(min: 160, ideal: 220, max: 360)
        } detail: {
            ImageBrowser(folder: folder, settings: $settings, filter: $filter,
                         folderTreeFocused: folderTreeFocused)
                .navigationTitle(folder.lastPathComponent)
                .id(folder)
                .id(settings.recursive)
                .id(revision)
                .frame(minWidth: 360, minHeight: 280)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("フォルダを開く…", systemImage: "folder.badge.plus") {
                            isChoosingFolder = true
                        }
                        .keyboardShortcut("o")
                        .disabled(pendingFolder != nil)
                        .help("フォルダを開く（⌘O）")
                    }
                }
        }
    }

    private func open(_ folder: URL) async {
        defer { pendingFolder = nil }
        do {
            try await FolderScanner.checkAccess(to: folder)
        } catch {
            if !Task.isCancelled { openError = "\(folder.path)\n\(error.localizedDescription)" }
            return
        }
        guard !Task.isCancelled else { return }
        root = folder
        selection = folder
        // Refresh the tree and thumbnails even when reopening the same folder.
        revision += 1
        do {
            try await recentFolders.record(folder)
        } catch {
            historyError = error.localizedDescription
        }
    }
}

#Preview {
    let database = AppDatabase(url: URL.temporaryDirectory.appending(path: "ImageViewerPreview/data.sqlite3"))
    ContentView()
        .environment(TagLibrary(database: database))
        .environment(RecentFolders(database: database))
}
