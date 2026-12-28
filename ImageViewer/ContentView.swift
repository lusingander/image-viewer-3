import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    private struct FolderRequest: Equatable {
        let url: URL
        var isDrop = false
    }

    @State private var isChoosingFolder = false
    @State private var pendingFolder: FolderRequest?
    @State private var openError: String?
    @State private var historyError: String?
    @State private var fileActionError: String?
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
                WelcomeView(choose: { isChoosingFolder = true }, open: { pendingFolder = FolderRequest(url: $0) })
                    .disabled(pendingFolder != nil)
            }
        }
        .frame(minWidth: 560, minHeight: 360)
        .modifier(FolderDropTarget(enabled: !isChoosingFolder && pendingFolder == nil) { folder in
            pendingFolder = FolderRequest(url: folder, isDrop: true)
        })
        .environment(tagEdits)
        .environment(folderTags)
        .onReceive(library.changes) { filter.apply($0) }
        .onChange(of: selection ?? root) { filter = ImageFilter() }
        .task(id: request) { await folderTags.load(request, from: library) }
        .task(id: pendingFolder) {
            if let pendingFolder { await open(pendingFolder) }
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder):
                pendingFolder = FolderRequest(url: folder)
            case .failure(let error):
                openError = error.localizedDescription
            }
        }
        .errorAlert("フォルダを開けません", message: $openError)
        .errorAlert("履歴を保存できません", message: $historyError)
        .errorAlert("操作を完了できません", message: $fileActionError)
        .errorAlert("タグを保存できません", message: $tagEdits.failure)
    }

    private func browser(root: URL) -> some View {
        let folder = selection ?? root
        let menus = FileMenus(root: root, failure: $fileActionError)
        return NavigationSplitView {
            VSplitView {
                List(selection: $selection) {
                    Section("フォルダ") {
                        FolderRow(folder: root, initiallyExpanded: true)
                    }
                }
                .id(revision)
                .listStyle(.sidebar)
                .environment(\.sidebarRowSize, .small)
                .environment(\.defaultMinListRowHeight, 24)
                .contextMenu(forSelectionType: URL.self) { ids in
                    if let id = ids.first { menus.folder(id) }
                }
                .focused($folderTreeFocused)
                .frame(minHeight: 120)
                TagSidebar(selection: $filter.tags)
                    .environment(\.defaultMinListRowHeight, 28)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 220, max: 360)
        } detail: {
            ImageBrowser(folder: folder, menus: menus, settings: $settings, filter: $filter,
                         folderTreeFocused: folderTreeFocused)
                .navigationTitle(folder.lastPathComponent)
                .id(folder)
                .id(settings.recursive)
                .id(revision)
                .frame(minWidth: 360, minHeight: 280)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button("ホームに戻る", systemImage: "house", action: closeFolder)
                            .disabled(isChoosingFolder || pendingFolder != nil)
                            .help("ホームに戻る")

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

    private func closeFolder() {
        folderTreeFocused = false
        selection = nil
        root = nil
    }

    private func open(_ request: FolderRequest) async {
        defer { pendingFolder = nil }
        let folder = request.url
        do {
            if request.isDrop {
                guard try await FolderScanner.acceptsDroppedFolder(folder) else { return }
            }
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

private struct FolderDropTarget: ViewModifier {
    let enabled: Bool
    let open: (URL) -> Void
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: URL.self, isEnabled: enabled) { urls, session in
                targeted = false
                guard enabled, session.itemsCount == 1, urls.count == 1, let url = urls.first else { return }
                open(url)
            }
            .dropConfiguration { session in
                DropConfiguration(operation: session.itemsCount == 1 ? .copy : .forbidden)
            }
            .onDropSessionUpdated { session in
                targeted = enabled && session.itemsCount == 1 &&
                    (session.phase == .entering || session.phase == .active)
            }
            .overlay {
                if enabled && targeted {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
    }
}

private extension View {
    func errorAlert(_ title: LocalizedStringKey, message: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        ), presenting: message.wrappedValue) { _ in
            Button("閉じる", role: .cancel) {}
        } message: { detail in
            Text(detail)
        }
    }
}

#Preview {
    let database = AppDatabase(url: URL.temporaryDirectory.appending(path: "ImageViewerPreview/data.sqlite3"))
    ContentView()
        .environment(TagLibrary(database: database))
        .environment(RecentFolders(database: database))
}
