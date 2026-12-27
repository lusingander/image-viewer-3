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

    @State private var loader = ThumbnailLoader()
    @State private var navigation = ImageNavigation()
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
                statusBar
            }
            .opacity(displayed == nil ? 1 : 0)
            .disabled(displayed != nil)
            .accessibilityHidden(displayed != nil)
            .overlay {
                if let position = navigation.position {
                    ImageViewerPane(position: position, loader: loader,
                                    move: navigation.move, close: navigation.close)
                }
            }
            .onChange(of: displayed) { old, new in
                guard new == nil, let last = old else { return }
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
            .onChange(of: list.sort) {
                if let selected = navigation.selected { proxy.scrollTo(selected, anchor: .center) }
            }
        }
        .task { await scan() }
        .task(id: settings.sort) { await reorder() }
    }

    private var controls: some View {
        HStack {
            Picker("表示形式", selection: $settings.mode) {
                Label("グリッド", systemImage: "square.grid.2x2").tag(BrowserSettings.Mode.grid)
                Label("リスト", systemImage: "list.bullet").tag(BrowserSettings.Mode.list)
            }
            .labelsHidden()
            .labelStyle(.iconOnly)
            .pickerStyle(.segmented)
            .fixedSize()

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
                ViewThatFits(in: .horizontal) {
                    Label("並び順", systemImage: "arrow.up.arrow.down")
                    Image(systemName: "arrow.up.arrow.down")
                }
            }
            .menuStyle(.borderlessButton)
            .help("並び順")
            Spacer()
            Toggle("サブフォルダを含める", isOn: $settings.recursive)
                .toggleStyle(.checkbox)
                .fixedSize()
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var results: some View {
        if let scanError {
            ContentUnavailableView("フォルダを読み込めません", systemImage: "folder.badge.questionmark",
                                   description: Text(scanError))
        } else if list.files.isEmpty && scanning {
            ProgressView("画像を探しています…")
        } else if list.files.isEmpty && failureCount > 0 {
            ContentUnavailableView("表示できる画像がありません", systemImage: "exclamationmark.triangle",
                                   description: Text("読み込めなかった項目があります。"))
        } else if list.files.isEmpty {
            ContentUnavailableView("画像が見つかりません", systemImage: "photo.on.rectangle",
                                   description: Text("表示できる形式の画像がありません。"))
        } else {
            Group {
                switch settings.mode {
                case .grid:
                    GeometryReader { area in
                        let width = area.size.width - 2 * ThumbnailGridLayout.inset
                        grid(ThumbnailGridLayout(width: width, thumbnailSize: settings.thumbnailSize,
                                                 captionHeight: captionHeight))
                    }
                case .list: table.focused($resultsFocused)
                }
            }
            .onKeyPress(.return) {
                guard let selected = navigation.selected, displayed == nil, !addingTag else { return .ignored }
                navigation.open(selected)
                return .handled
            }
        }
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
        .onAppear { resultsFocused = true }
        .onChange(of: layout, initial: true) {
            // Key repeats must read the latest layout even if the handler predates a resize.
            activeGrid = layout
            revealGridSelection()
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { key in
            guard displayed == nil, !addingTag, let activeGrid,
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
        )) {
            TableColumn("ファイル名", sortUsing: ImageSort(field: .name)) { file in
                Text(file.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.url.path)
            }
            .width(min: 90, ideal: 240)
            TableColumn("フォルダ", sortUsing: ImageSort(field: .folder)) { file in
                Text(file.folderPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.url.deletingLastPathComponent().path)
            }
            .width(min: 90, ideal: 200)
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
            if scanning { ProgressView().controlSize(.small) }
            Text(scanning ? "走査中  \(list.files.count) 枚" : "\(list.files.count) 枚")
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

    private func reorder() async {
        guard list.sort != settings.sort else { return }
        do {
            let sorted = try await list.updating(sort: settings.sort)
            // A newer batch already includes the requested order.
            if !Task.isCancelled, sorted.sort == settings.sort, sorted.files.count == list.files.count {
                navigation.list = sorted
            }
        } catch is CancellationError {
            return
        } catch {
            scanError = error.localizedDescription
        }
    }

    private func scan() async {
        guard scanning else { return }
        // Discard partial results if SwiftUI restarts an interrupted scan.
        navigation.list = ImageList()
        failureCount = 0
        firstFailure = nil
        do {
            try await FolderScanner.scan(in: folder, recursive: settings.recursive) { batch in
                // Retry the same batch if the user changed the order while sorting.
                while true {
                    let updated = try await list.updating(with: batch.images, sort: settings.sort)
                    try Task.checkCancellation()
                    if updated.sort == settings.sort {
                        navigation.list = updated
                        break
                    }
                }
                failureCount += batch.failureCount
                if firstFailure == nil { firstFailure = batch.firstFailure }
            }
        } catch {
            guard !Task.isCancelled else { return }
            scanError = error.localizedDescription
        }
        if !Task.isCancelled { scanning = false }
    }
}
