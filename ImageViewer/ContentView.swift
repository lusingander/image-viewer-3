import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var isChoosingFolder = false
    @State private var openError: String?
    @State private var root: URL?
    @State private var selection: URL?
    @State private var revision = 0
    @State private var settings = BrowserSettings()
    @State private var filter = ImageFilter()
    @Environment(TagLibrary.self) private var library
    @State private var folderTags = FolderTags()
    @State private var tagEdits = TagEdits()

    var body: some View {
        let request = FolderTags.Request(folder: selection ?? root, recursive: settings.recursive,
                                         revision: library.revision, retry: folderTags.retry)
        NavigationSplitView {
            VSplitView {
                List(selection: $selection) {
                    Section("フォルダ") {
                        if let root {
                            FolderRow(folder: root, initiallyExpanded: true)
                        } else {
                            Label("未選択", systemImage: "folder")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .id(revision)
                .listStyle(.sidebar)
                .frame(minHeight: 120)
                TagSidebar(selection: $filter.tags)
                    .frame(minHeight: 90, idealHeight: 200)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 220, max: 360)
        } detail: {
            Group {
                if let folder = selection ?? root {
                    ImageBrowser(folder: folder, settings: $settings, filter: $filter)
                        .navigationTitle(folder.lastPathComponent)
                        .id(folder)
                        .id(settings.recursive)
                        .id(revision)
                } else {
                    welcome
                }
            }
            .frame(minWidth: 360, minHeight: 280)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("フォルダを開く…", systemImage: "folder.badge.plus") {
                        isChoosingFolder = true
                    }
                    .keyboardShortcut("o")
                    .help("フォルダを開く（⌘O）")
                }
            }
        }
        .frame(minWidth: 560, minHeight: 360)
        .environment(tagEdits)
        .environment(folderTags)
        .onChange(of: selection ?? root) { filter = ImageFilter() }
        .task(id: request) { await folderTags.load(request, from: library) }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder):
                root = folder
                selection = folder
                // Refresh the tree and thumbnails even when reopening the same folder.
                revision += 1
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
        .alert("タグを保存できません", isPresented: Binding(
            get: { tagEdits.failure != nil },
            set: { if !$0 { tagEdits.failure = nil } }
        )) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(tagEdits.failure ?? "")
        }
    }

    private var welcome: some View {
        ContentUnavailableView {
            Label("フォルダを開いてください", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text("フォルダ内の画像がここに表示されます。")
        } actions: {
            Button("フォルダを開く…") { isChoosingFolder = true }
                .buttonStyle(.borderedProminent)
        }
    }
}

#Preview {
    let database = AppDatabase(url: URL.temporaryDirectory.appending(path: "ImageViewerPreview/data.sqlite3"))
    ContentView()
        .environment(TagLibrary(database: database))
}
