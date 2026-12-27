import SwiftUI

struct ThumbnailCell: View {
    let url: URL
    let layout: ThumbnailGridLayout
    let loader: ThumbnailLoader
    @Environment(\.displayScale) private var displayScale
    @State private var visible = false
    @State private var image: CGImage?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: ThumbnailGridLayout.captionSpacing) {
            RoundedRectangle(cornerRadius: 6)
                .fill(.quaternary.opacity(0.5))
                .frame(height: layout.thumbnailSize)
                .overlay {
                    if let image {
                        Image(decorative: image, scale: displayScale)
                            .resizable()
                            .scaledToFit()
                    } else if let failure {
                        Label("読み込み失敗", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help(failure)
                    } else {
                        Image(systemName: "photo")
                            .foregroundStyle(.tertiary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(url.lastPathComponent)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(height: layout.captionHeight)
        }
        .help(failure.map { "\(url.path)\n\($0)" } ?? url.path)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onDisappear { image = nil }
        .task(id: visible ? pixelSize : nil) {
            guard visible else {
                image = nil
                return
            }
            do {
                let thumbnail = try await loader.thumbnail(for: url, pixels: pixelSize)
                guard !Task.isCancelled else { return }
                image = thumbnail
                failure = nil
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
                image = nil
            }
        }
    }

    // Round up to 128-pixel increments to reuse thumbnails as the slider moves.
    private var pixelSize: Int {
        Int(ceil(layout.thumbnailSize * displayScale / 128)) * 128
    }
}
