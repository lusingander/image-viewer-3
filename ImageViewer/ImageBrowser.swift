import SwiftUI

struct BrowserSettings {
    enum Mode { case grid, list }

    var mode = Mode.grid
    var sort = ImageSort(field: .name)
    var recursive = true
    var thumbnailSize = 160.0
}

struct ImageBrowser: View {
    let folder: URL
    @Binding var settings: BrowserSettings
    @Binding var filter: ImageFilter
    let folderTreeFocused: Bool

    @Environment(TagLibrary.self) private var library
    @Environment(FolderTags.self) private var folderTags
    @State private var allImages = ImageList()
    @State private var matches = TagMatches()
    @State private var applied: Search?
    @FocusState private var searching: Bool

    private struct Search: Equatable {
        let filename: String
        let query: TagMatches.Query?
        let count: Int
        let sort: ImageSort
    }

    private var tagQuery: TagMatches.Query? {
        guard !filter.tags.isEmpty else { return nil }
        return TagMatches.Query(tags: filter.tags, revision: library.revision, retry: folderTags.retry)
    }

    private var search: Search? {
        let query = tagQuery
        guard matches.ready(for: query) else { return nil }
        return Search(filename: filter.filename, query: query, count: allImages.files.count, sort: allImages.sort)
    }

    private var changingFilter: Bool {
        guard let applied else { return false }
        return applied.filename != filter.filename || applied.query != tagQuery
    }

    @State private var loader = ThumbnailLoader()
    @State private var navigation = ImageNavigation()
    @State private var columns = TableColumnCustomization<ImageFile>()
    @State private var activeGrid: ThumbnailGridLayout?
    @State private var gridPosition = ScrollPosition()
    @State private var gridVisibleRect = CGRect.zero
    @ScaledMetric(relativeTo: .callout) private var captionHeight = 18.0
    @State private var addingTag = false
    @State private var scanning = true
    @State private var scanError: String?
    @State private var failureCount = 0
    @State private var firstFailure: String?
    @FocusState private var resultsFocused: Bool

    private var list: ImageList { navigation.list }
    private var displayed: URL? { navigation.position?.file.id }

    var body: some View {
        // Keep the browser mounted so that returning without navigating preserves the exact offset.
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                controls
                Divider()
                if let firstFailure {
                    Label("読み込めなかった項目が \(failureCount) 件あります。\n\(firstFailure)",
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
                    ImageViewerPane(position: position, loader: loader,
                                    move: navigation.move, close: navigation.close)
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
            .onChange(of: applied) { old, new in
                guard displayed == nil else { return }
                let tagsChanged = old?.query?.tags != new?.query?.tags
                if tagsChanged { focusResultsIfNeeded() }
                guard let selected = navigation.selected,
                      old?.sort != new?.sort || old?.filename != new?.filename || tagsChanged
                else { return }
                proxy.scrollTo(selected, anchor: .center)
            }
        }
        .task { await scan() }
        .task(id: settings.sort) { await reorder() }
        .task(id: tagQuery) { [tagQuery] in
            guard tagQuery == self.tagQuery else { return }
            await matches.load(tagQuery, in: folder, recursive: settings.recursive, from: library)
            if !Task.isCancelled, matches.loadError != nil, tagQuery == self.tagQuery {
                navigation.list = ImageList()
                applied = nil
            }
        }
        .task(id: search) { [search] in
            if let search { await apply(search) }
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
                Picker("並び順", selection: $settings.sort) {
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
        if let scanError {
            ContentUnavailableView("フォルダを読み込めません", systemImage: "folder.badge.questionmark",
                                   description: Text(scanError))
        } else if let tagError = matches.loadError, !filter.tags.isEmpty {
            ContentUnavailableView {
                Label("タグで絞り込めません", systemImage: "exclamationmark.triangle")
            } description: {
                Text(tagError)
            } actions: {
                Button("再読み込み") { folderTags.retry += 1 }
                Button("タグの絞り込みを解除") { filter.tags.removeAll() }
            }
        } else if list.files.isEmpty && scanning {
            ProgressView("画像を探しています…")
        } else if allImages.files.isEmpty && failureCount > 0 {
            ContentUnavailableView("表示できる画像がありません", systemImage: "exclamationmark.triangle",
                                   description: Text("読み込めなかった項目があります。"))
        } else if allImages.files.isEmpty {
            ContentUnavailableView("画像が見つかりません", systemImage: "photo.on.rectangle",
                                   description: Text("表示できる形式の画像がありません。"))
        } else if list.files.isEmpty && (search == nil || applied != search) {
            ProgressView("絞り込んでいます…")
        } else if list.files.isEmpty {
            ContentUnavailableView {
                Label("検索結果がありません", systemImage: "magnifyingglass")
            } actions: {
                Button("すべての条件を解除") { filter = ImageFilter() }
            }
        } else {
            Group {
                switch settings.mode {
                case .grid:
                    GeometryReader { area in
                        let width = area.size.width - 2 * ThumbnailGridLayout.inset
                        grid(ThumbnailGridLayout(width: width, thumbnailSize: settings.thumbnailSize,
                                                 captionHeight: captionHeight))
                    }
                case .list:
                    table
                        .focused($resultsFocused)
                        .onAppear(perform: focusResultsIfNeeded)
                }
            }
            // Replace the results when the sorted snapshot arrives. Diffing thousands of
            // moved rows makes the table measure inserted rows on the main thread.
            .id(list.sort)
            .disabled(changingFilter)
            .onKeyPress(.return) {
                guard let selected = navigation.selected, displayed == nil, !addingTag, !searching else { return .ignored }
                navigation.open(selected)
                return .handled
            }
        }
    }

    private func focusResultsIfNeeded() {
        guard !folderTreeFocused, !searching, !addingTag else { return }
        resultsFocused = true
    }

    private func grid(_ layout: ThumbnailGridLayout) -> some View {
        let column = GridItem(.flexible(minimum: 0), spacing: ThumbnailGridLayout.spacing)
        return ScrollView {
            LazyVGrid(columns: Array(repeating: column, count: layout.columns),
                      spacing: ThumbnailGridLayout.rowSpacing) {
                ForEach(list.files) { file in
                    ThumbnailCell(url: file.url, layout: layout, loader: loader)
                        .padding(ThumbnailGridLayout.cellPadding)
                        .background {
                            if navigation.selected == file.id {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Color.accentColor.opacity(0.16))
                                    .strokeBorder(Color.accentColor, lineWidth: 2)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { open(file.id) }
                        .simultaneousGesture(TapGesture().onEnded {
                            navigation.selected = file.id
                            resultsFocused = true
                        })
                }
            }
            .padding(ThumbnailGridLayout.inset)
        }
        .scrollPosition($gridPosition)
        .onScrollGeometryChange(for: CGRect.self) { $0.visibleRect } action: { old, new in
            gridVisibleRect = new
            // A resize may also change columns. Let the new layout handle that case.
            if old.size != new.size, activeGrid == layout { revealGridSelection() }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($resultsFocused)
        .onAppear(perform: focusResultsIfNeeded)
        .onChange(of: layout, initial: true) {
            // Key repeats must read the latest layout even if the handler predates a resize.
            activeGrid = layout
            revealGridSelection()
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { key in
            guard displayed == nil, !addingTag, !searching, let activeGrid,
                  key.modifiers.intersection([.command, .control, .option, .shift]).isEmpty
            else { return .ignored }
            let direction: ImageNavigation.GridDirection
            switch key.key {
            case .leftArrow: direction = .left
            case .rightArrow: direction = .right
            case .upArrow: direction = .up
            case .downArrow: direction = .down
            default: return .ignored
            }
            navigation.moveSelection(direction, in: activeGrid)
            revealGridSelection()
            return .handled
        }
    }

    private func revealGridSelection() {
        guard displayed == nil, let activeGrid, let index = navigation.selectedIndex,
              let offset = activeGrid.scrollOffset(for: index, visible: gridVisibleRect) else { return }
        // Another key press can arrive before the scroll view reports its new offset.
        gridVisibleRect.origin.y = offset
        gridPosition.scrollTo(y: offset)
    }

    private var table: some View {
        @Bindable var navigation = navigation
        return Table(list.files, selection: $navigation.selected, sortOrder: Binding(
            get: { [settings.sort] },
            set: { if let first = $0.first { settings.sort = first } }
        ), columnCustomization: $columns) {
            TableColumn("ファイル名", sortUsing: ImageSort(field: .name)) { file in
                Text(file.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.url.path)
            }
            .width(min: 90, ideal: 240)
            .customizationID("name")
            TableColumn("フォルダ", sortUsing: ImageSort(field: .folder)) { file in
                Text(file.folderPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.url.deletingLastPathComponent().path)
            }
            .width(min: 90, ideal: 200)
            .customizationID("folder")
            TableColumn("作成日時", sortUsing: ImageSort(field: .created)) { file in
                if let created = file.created {
                    Text(created, format: .dateTime.year().month(.twoDigits).day().hour().minute().second())
                        .monospacedDigit()
                        .lineLimit(1)
                } else {
                    Text("—")
                }
            }
            .width(min: 155, ideal: 180)
            .customizationID("created")
        }
        .contextMenu(forSelectionType: URL.self) { ids in
            if let id = ids.first { Button("開く") { open(id) } }
        } primaryAction: { ids in
            if let id = ids.first { open(id) }
        }
    }

    private func open(_ id: URL) {
        navigation.selected = id
        navigation.open(id)
    }

    private var statusBar: some View {
        HStack {
            if scanning {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("走査中")
                    .help("画像を探しています…")
            }
            Text(status)
                .monospacedDigit()
            Spacer()
            if settings.mode == .grid {
                Slider(value: $settings.thumbnailSize, in: 96...288, step: 16) {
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
        if !filter.tags.isEmpty, matches.loadError != nil { return "全 \(allImages.files.count) 枚" }
        if changingFilter || search == nil { return "絞り込み中…" }
        if filter.isActive { return "\(list.files.count) / \(allImages.files.count) 枚" }
        return "\(allImages.files.count) 枚"
    }

    private func apply(_ request: Search) async {
        guard request == search else { return }
        do {
            let paths = request.query == nil ? nil : matches.paths
            let result = try await allImages.filtered(filename: request.filename, paths: paths)
            guard !Task.isCancelled, request == search else { return }
            navigation.list = result
            applied = request
        } catch is CancellationError {
            return
        } catch {
            scanError = error.localizedDescription
        }
    }

    private func reorder() async {
        guard allImages.sort != settings.sort else { return }
        do {
            let sorted = try await allImages.updating(sort: settings.sort)
            // A newer batch already includes the requested order.
            if !Task.isCancelled, sorted.sort == settings.sort, sorted.files.count == allImages.files.count {
                allImages = sorted
            }
        } catch is CancellationError {
            return
        } catch {
            scanError = error.localizedDescription
        }
    }

    private func merging(_ images: [ImageFile], into scanned: ImageList) async throws -> ImageList {
        // Retry the same batch if the user changed the order while sorting.
        while true {
            let updated = try await scanned.updating(with: images, sort: settings.sort)
            try Task.checkCancellation()
            if updated.sort == settings.sort { return updated }
        }
    }

    private func scan() async {
        guard scanning else { return }
        // Discard partial results if SwiftUI restarts an interrupted scan.
        allImages = ImageList()
        failureCount = 0
        firstFailure = nil
        var scanned = ImageList()
        var nextGridUpdate = ContinuousClock.now
        do {
            try await FolderScanner.scan(in: folder, recursive: settings.recursive) { batch in
                failureCount += batch.failureCount
                if firstFailure == nil { firstFailure = batch.firstFailure }
                scanned = try await merging(batch.images, into: scanned)
                // Keep merging small batches, but limit how often visible thumbnails move.
                // A slow directory enumeration can yield just one file in the first batch.
                if settings.mode == .list || allImages.files.count < 48 ||
                    scanned.sort != allImages.sort || .now >= nextGridUpdate {
                    allImages = scanned
                    nextGridUpdate = .now.advanced(by: .milliseconds(200))
                }
            }
            if scanned.files.count > allImages.files.count {
                allImages = try await merging([], into: scanned)
            }
        } catch {
            guard !Task.isCancelled else { return }
            scanError = error.localizedDescription
        }
        if !Task.isCancelled { scanning = false }
    }
}
