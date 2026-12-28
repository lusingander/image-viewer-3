import SwiftUI

struct ImageBrowser: View {
    let folder: URL
    let menus: FileMenus
    @Binding var settings: BrowserSettings
    @Binding var filter: ImageFilter
    let folderTreeFocused: Bool

    @Environment(TagLibrary.self) private var library
    @Environment(FolderTags.self) private var folderTags
    @State private var model = ImageBrowserModel()
    @FocusState private var searching: Bool

    private var navigation: ImageNavigation { model.navigation }

    private var tagQuery: TagMatches.Query? {
        guard !filter.tags.isEmpty else { return nil }
        return TagMatches.Query(tags: Set(filter.tags.keys), revision: library.revision, retry: folderTags.retry)
    }

    private var search: ImageBrowserModel.Search? {
        model.search(filename: filter.filename, query: tagQuery)
    }

    private var changingFilter: Bool {
        guard let applied = model.applied else { return false }
        return applied.filename != filter.filename || applied.query != tagQuery
    }

    @State private var loader = ThumbnailLoader()
    @State private var columns = TableColumnCustomization<ImageFile>()
    @State private var gridPosition = ScrollPosition()
    @State private var addingTag = false
    @FocusState private var resultsFocused: Bool

    private var list: ImageList { navigation.list }
    private var displayed: URL? { navigation.position?.file.id }

    private var canOpenSelection: Bool {
        displayed == nil && !changingFilter && !addingTag && !searching
    }

    private var searchActions: SearchActions? {
        guard displayed == nil, !addingTag else { return nil }
        return SearchActions(focus: { searching = true }, clear: filter.isActive ? { clearSearch() } : nil)
    }

    private func clearSearch() {
        filter = ImageFilter()
    }

    var body: some View {
        // Keep the browser mounted so that returning without navigating preserves the exact offset.
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                controls
                Divider()
                if let firstFailure = model.firstFailure {
                    Label("読み込めなかった項目が \(model.failureCount) 件あります。\n\(firstFailure)",
                          systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .lineLimit(3)
                        .help(firstFailure)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.orange.opacity(0.1))
                }
                results
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                TagEditor(image: displayed == nil ? navigation.selected : nil, adding: $addingTag)
                    .disabled(changingFilter)
                statusBar
            }
            .opacity(displayed == nil ? 1 : 0)
            .disabled(displayed != nil)
            .accessibilityHidden(displayed != nil)
            .overlay {
                if let position = navigation.position {
                    ImageViewerPane(position: position, loader: loader, navigation: navigation)
                        .disabled(changingFilter)
                }
            }
            .onChange(of: displayed) { old, new in
                guard new == nil, let last = old, list.position(of: last) != nil else { return }
                resultsFocused = true
                if navigation.selected != last {
                    navigation.selected = last
                    proxy.scrollTo(last, anchor: .center)
                }
            }
            .onChange(of: settings.mode) {
                resultsFocused = true
                if let selected = navigation.selected { proxy.scrollTo(selected, anchor: .center) }
            }
            .onChange(of: addingTag) {
                if !addingTag, displayed == nil { resultsFocused = true }
            }
            .onChange(of: model.applied) { old, new in
                guard displayed == nil else { return }
                let tagsChanged = old?.query?.tags != new?.query?.tags
                if tagsChanged { focusResultsIfNeeded() }
                guard let selected = navigation.selected,
                      old?.sort != new?.sort || old?.filename != new?.filename || tagsChanged
                else { return }
                proxy.scrollTo(selected, anchor: .center)
            }
        }
        .focusedSceneValue(\.browserSettings, displayed == nil && !addingTag ? $settings : nil)
        .focusedSceneValue(\.searchActions, searchActions)
        .task { await model.scan(in: folder, recursive: settings.recursive) { settings } }
        .task(id: settings.sort) { await model.reorder { settings.sort } }
        .task(id: tagQuery) { [tagQuery] in
            await model.loadTags(tagQuery, in: folder, recursive: settings.recursive, from: library) {
                self.tagQuery
            }
        }
        .task(id: search) { [search] in
            if let search { await model.apply(search) { self.search } }
        }
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                searchField.frame(minWidth: 175, idealWidth: 210, maxWidth: 360)
                displayControls
            }
            VStack {
                searchField
                displayControls
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("ファイル名を検索", text: $filter.filename)
                .textFieldStyle(.plain)
                .focused($searching)
                .onSubmit { resultsFocused = true }
                .onExitCommand { filter.filename = "" }
            if !filter.filename.isEmpty {
                Button("ファイル名の検索を解除", systemImage: "xmark.circle.fill") {
                    filter.filename = ""
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
    }

    private var displayControls: some View {
        HStack {
            Picker("表示形式", selection: $settings.mode) {
                Label("グリッド", systemImage: "square.grid.2x2").tag(BrowserSettings.Mode.grid)
                Label("リスト", systemImage: "list.bullet").tag(BrowserSettings.Mode.list)
            }
            .labelsHidden()
            .labelStyle(.iconOnly)
            .pickerStyle(.segmented)
            .fixedSize()
            .help("グリッド／リスト表示を切り替える")

            Menu {
                ImageSortPicker(sort: $settings.sort)
            } label: {
                Label("並び順", systemImage: "arrow.up.arrow.down")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("並び順")

            Toggle(isOn: $settings.recursive) {
                folderScopeIcon
                    .accessibilityLabel("サブフォルダを含める")
            }
            .toggleStyle(.button)
            .fixedSize()
            .help(settings.recursive ? "サブフォルダを含める（オン）" : "サブフォルダを含める（オフ）")
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var folderScopeIcon: some View {
        ZStack {
            if settings.recursive {
                let folder = Image(systemName: "folder.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 11, height: 8)
                folder.offset(x: -5, y: -4.5)
                folder.offset(x: 5, y: 4.5)
                Path { path in
                    path.move(to: CGPoint(x: 4, y: 9.5))
                    path.addLine(to: CGPoint(x: 4, y: 13))
                    path.addLine(to: CGPoint(x: 8, y: 13))
                }
                .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
            } else {
                Image(systemName: "folder")
            }
        }
        .frame(width: 21, height: 17)
    }

    @ViewBuilder private var results: some View {
        if let scanError = model.scanError {
            ContentUnavailableView("フォルダを読み込めません", systemImage: "folder.badge.questionmark",
                                   description: Text(scanError))
        } else if let tagError = model.matches.loadError, !filter.tags.isEmpty {
            ContentUnavailableView {
                Label("タグで絞り込めません", systemImage: "exclamationmark.triangle")
            } description: {
                Text(tagError)
            } actions: {
                Button("再読み込み") { folderTags.retry += 1 }
                Button("タグの絞り込みを解除") { filter.tags.removeAll() }
            }
        } else if list.files.isEmpty && model.scanning {
            ProgressView("画像を探しています…")
        } else if model.allImages.files.isEmpty && model.failureCount > 0 {
            ContentUnavailableView("表示できる画像がありません", systemImage: "exclamationmark.triangle",
                                   description: Text("読み込めなかった項目があります。"))
        } else if model.allImages.files.isEmpty {
            ContentUnavailableView("画像が見つかりません", systemImage: "photo.on.rectangle",
                                   description: Text("表示できる形式の画像がありません。"))
        } else if list.files.isEmpty && (search == nil || model.applied != search) {
            ProgressView("絞り込んでいます…")
        } else if list.files.isEmpty {
            ContentUnavailableView {
                Label("検索結果がありません", systemImage: "magnifyingglass")
            } actions: {
                Button("すべての条件を解除", action: clearSearch)
            }
        } else {
            Group {
                switch settings.mode {
                case .grid:
                    ImageGrid(navigation: navigation, menus: menus, loader: loader, thumbnailSize: settings.thumbnailSize,
                              position: $gridPosition, focused: $resultsFocused, editing: addingTag || searching,
                              focusIfNeeded: focusResultsIfNeeded, open: open)
                case .list:
                    @Bindable var navigation = model.navigation
                    ImageTable(files: list.files, menus: menus, selection: $navigation.selected, sort: $settings.sort,
                               columns: $columns, open: open)
                        .focused($resultsFocused)
                        .onAppear(perform: focusResultsIfNeeded)
                }
            }
            // Replace the results when the sorted snapshot arrives. Diffing thousands of
            // moved rows makes the table measure inserted rows on the main thread.
            .id(list.sort)
            .disabled(changingFilter)
            .focusedSceneValue(canOpenSelection ? navigation : nil)
            .onKeyPress(.return) {
                guard canOpenSelection, let selected = navigation.selected else { return .ignored }
                navigation.open(selected)
                return .handled
            }
        }
    }

    private func focusResultsIfNeeded() {
        guard !folderTreeFocused, !searching, !addingTag else { return }
        resultsFocused = true
    }

    private func open(_ id: URL) {
        navigation.selected = id
        navigation.open(id)
    }

    private var statusBar: some View {
        HStack {
            if model.scanning {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("走査中")
                    .help("画像を探しています…")
            }
            Text(status)
                .monospacedDigit()
            Spacer()
            if settings.mode == .grid {
                Slider(value: $settings.thumbnailSize, in: BrowserSettings.thumbnailRange,
                       step: BrowserSettings.thumbnailStep) {
                    Text("サムネイルサイズ")
                } minimumValueLabel: {
                    Image(systemName: "square.grid.3x3")
                } maximumValueLabel: {
                    Image(systemName: "square.grid.2x2")
                }
                .labelsHidden()
                .frame(maxWidth: 180)
                .help("サムネイルサイズ")
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var status: String {
        if !filter.tags.isEmpty, model.matches.loadError != nil { return "全 \(model.allImages.files.count) 枚" }
        if changingFilter || search == nil { return "絞り込み中…" }
        if filter.isActive { return "\(list.files.count) / \(model.allImages.files.count) 枚" }
        return "\(model.allImages.files.count) 枚"
    }
}

struct ImageSortPicker: View {
    @Binding var sort: ImageSort

    var body: some View {
        Picker("並び順", selection: $sort) {
            Text("ファイル名（昇順）").tag(ImageSort(field: .name))
            Text("ファイル名（降順）").tag(ImageSort(field: .name, order: .reverse))
            Divider()
            Text("フォルダ（昇順）").tag(ImageSort(field: .folder))
            Text("フォルダ（降順）").tag(ImageSort(field: .folder, order: .reverse))
            Divider()
            Text("作成日時（新しい順）").tag(ImageSort(field: .created, order: .reverse))
            Text("作成日時（古い順）").tag(ImageSort(field: .created))
        }
        .pickerStyle(.inline)
    }
}
