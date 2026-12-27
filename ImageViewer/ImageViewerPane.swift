import SwiftUI
import OSLog

struct ImageViewerPane: View {
    let position: ImageList.Position
    let loader: ThumbnailLoader
    let move: (ImageNavigation.Direction) -> Void
    let close: () -> Void
    @Environment(\.isEnabled) private var enabled
    @FocusState private var focused: Bool
    @State private var addingTag = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button("一覧に戻る", systemImage: "chevron.backward", action: close)
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(addingTag ? nil : .cancelAction)
                    .help("一覧に戻る（Esc）")
                Text(position.file.name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity)
                    .help(position.file.url.path)
                Text("\(position.number) / \(position.count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize()
                ControlGroup {
                    Button("前の画像", systemImage: "chevron.left") { move(.previous) }
                        .disabled(position.previous == nil)
                        .help("前の画像（←）")
                    Button("次の画像", systemImage: "chevron.right") { move(.next) }
                        .disabled(position.next == nil)
                        .help("次の画像（→）")
                }
                .labelStyle(.iconOnly)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()
            ImageDetail(url: position.file.url, loader: loader, addingTag: $addingTag)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onChange(of: position.file.id, initial: true) {
            addingTag = false
            focused = true
        }
        .onChange(of: addingTag) {
            if !addingTag { focused = true }
        }
        .onChange(of: enabled) {
            if enabled, !addingTag { focused = true }
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { key in
            guard !addingTag else { return .ignored }
            move(key.key == .leftArrow ? .previous : .next)
            return .handled
        }
        .task(id: [position.next, position.previous], priority: .utility) {
            for url in [position.next, position.previous].compactMap({ $0 }) {
                do {
                    _ = try await loader.load(url, pixels: ImageDetail.previewPixels)
                } catch {
                    guard !Task.isCancelled else { return }
                    // Retry in the foreground and show the error only if this image is opened.
                    Logger().debug("Preview prefetch failed: \(error.localizedDescription, privacy: .private)")
                }
            }
        }
    }
}

private struct ImageDetail: View {
    static let previewPixels = 2048
    let url: URL
    let loader: ThumbnailLoader
    @Binding var addingTag: Bool
    @Environment(\.displayScale) private var displayScale
    @State private var loadedURL: URL?
    @State private var image: DecodedImage?
    @State private var failure: String?
    @State private var bounds = CGSize.zero
    @State private var zoom: CGFloat?
    @State private var offset = CGSize.zero
    @GestureState private var magnification: CGFloat = 1
    @GestureState private var translation = CGSize.zero

    var body: some View {
        let current = loadedURL == url && failure == nil ? image : nil
        let viewport = current.map { ImageViewport(pixels: $0.pixelSize, bounds: bounds, displayScale: displayScale) }
        VStack(spacing: 0) {
            Group {
                if loadedURL == url, let failure {
                    ContentUnavailableView("画像を読み込めません", systemImage: "exclamationmark.triangle",
                                           description: Text(failure))
                } else if let image = current, let viewport {
                    canvas(image, viewport: viewport)
                        .id(url)
                } else {
                    ProgressView("画像を読み込んでいます…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { bounds = $0 }
            TagEditor(image: url, adding: $addingTag)
                .disabled(current == nil)
            zoomControls(viewport)
                .disabled(viewport == nil)
        }
        .task(id: url) {
            guard !Task.isCancelled else { return }
            image = nil
            failure = nil
            zoom = nil
            offset = .zero
            await load(pixels: Self.previewPixels)
        }
    }

    private func zoomControls(_ viewport: ImageViewport?) -> some View {
        let scale = viewport.map { $0.limited((zoom ?? $0.fit) * magnification) }
        return HStack {
            Button("全体表示", systemImage: "arrow.up.left.and.arrow.down.right.rectangle") {
                zoom = nil
                offset = .zero
            }
            .labelStyle(.iconOnly)
            .help("全体表示")
            Button("100%") {
                zoom = 1
                offset = .zero
            }
            .help("原寸表示（100%）")
            Spacer()
            Button("縮小", systemImage: "minus.magnifyingglass") {
                if let viewport { changeZoom(by: 0.8, in: viewport) }
            }
            .labelStyle(.iconOnly)
            .help("縮小")
            .disabled(scale == viewport?.limited(0))
            Text(scale.map { Double($0).formatted(.percent.precision(.fractionLength(0))) } ?? "—")
                .monospacedDigit()
                .frame(minWidth: 48)
            Button("拡大", systemImage: "plus.magnifyingglass") {
                if let viewport { changeZoom(by: 1.25, in: viewport) }
            }
            .labelStyle(.iconOnly)
            .help("拡大")
            .disabled(scale == viewport?.limited(.infinity))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func canvas(_ image: DecodedImage, viewport: ImageViewport) -> some View {
        let scale = viewport.limited((zoom ?? viewport.fit) * magnification)
        let size = viewport.size(at: scale)
        let pan = CGSize(width: offset.width * magnification + translation.width,
                         height: offset.height * magnification + translation.height)
        return Color.black.opacity(0.9)
            .overlay {
                Image(decorative: image.bitmap, scale: displayScale)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .offset(viewport.clamped(pan, at: scale))
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture()
                .updating($translation) { value, state, _ in state = value.translation }
                .onEnded { value in
                    let target = CGSize(width: offset.width + value.translation.width,
                                        height: offset.height + value.translation.height)
                    offset = viewport.clamped(target, at: zoom ?? viewport.fit)
                })
            .simultaneousGesture(MagnifyGesture()
                .updating($magnification) { value, state, _ in state = value.magnification }
                .onEnded { changeZoom(by: $0.magnification, in: viewport) })
            .onChange(of: viewport) {
                offset = viewport.clamped(offset, at: zoom ?? viewport.fit)
            }
            .task(id: zoom ?? viewport.fit) {
                let longest = max(image.pixelSize.width, image.pixelSize.height)
                let needed = Int(ceil(longest * min(1, zoom ?? viewport.fit)))
                let current = max(image.bitmap.width, image.bitmap.height)
                if needed > current + 1 {
                    await load(pixels: min(Int(longest), ((needed + 511) / 512) * 512))
                }
            }
    }

    private func changeZoom(by factor: CGFloat, in viewport: ImageViewport) {
        let current = zoom ?? viewport.fit
        let next = viewport.limited(current * factor)
        let scaled = CGSize(width: offset.width * next / current, height: offset.height * next / current)
        offset = viewport.clamped(scaled, at: next)
        zoom = next
    }

    private func load(pixels: Int) async {
        do {
            let result = try await loader.load(url, pixels: pixels)
            guard !Task.isCancelled else { return }
            image = result
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
        loadedURL = url
    }
}
