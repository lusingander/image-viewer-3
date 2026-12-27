import SwiftUI

struct ImageGrid: View {
    let navigation: ImageNavigation
    let menus: FileMenus
    let loader: ThumbnailLoader
    let thumbnailSize: Double
    @Binding var position: ScrollPosition
    @FocusState.Binding var focused: Bool
    let editing: Bool
    let focusIfNeeded: () -> Void
    let open: (URL) -> Void

    @State private var activeGrid: ThumbnailGridLayout?
    @State private var visibleRect = CGRect.zero
    @ScaledMetric(relativeTo: .callout) private var captionHeight = 18.0

    var body: some View {
        GeometryReader { area in
            let width = area.size.width - 2 * ThumbnailGridLayout.inset
            grid(ThumbnailGridLayout(width: width, thumbnailSize: thumbnailSize, captionHeight: captionHeight))
        }
    }

    private func grid(_ layout: ThumbnailGridLayout) -> some View {
        let column = GridItem(.flexible(minimum: 0), spacing: ThumbnailGridLayout.spacing)
        return ScrollView {
            LazyVGrid(columns: Array(repeating: column, count: layout.columns),
                      spacing: ThumbnailGridLayout.rowSpacing) {
                ForEach(navigation.list.files) { file in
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
                            focused = true
                        })
                        .contextMenu { menus.image(file.url, open: open) }
                }
            }
            .padding(ThumbnailGridLayout.inset)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGRect.self) { $0.visibleRect } action: { old, new in
            visibleRect = new
            // A resize may also change columns. Let the new layout handle that case.
            if old.size != new.size, activeGrid == layout { revealGridSelection() }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear(perform: focusIfNeeded)
        .onChange(of: layout, initial: true) {
            // Key repeats must read the latest layout even if the handler predates a resize.
            activeGrid = layout
            revealGridSelection()
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { key in
            guard navigation.position == nil, !editing, let activeGrid,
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
        guard navigation.position == nil, let activeGrid, let index = navigation.selectedIndex,
              let offset = activeGrid.scrollOffset(for: index, visible: visibleRect) else { return }
        // Another key press can arrive before the scroll view reports its new offset.
        visibleRect.origin.y = offset
        position.scrollTo(y: offset)
    }
}
