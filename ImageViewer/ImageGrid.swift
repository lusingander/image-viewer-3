import SwiftUI

struct ImageGrid: View {
    let folder: URL
    @Binding var recursive: Bool
    @Binding var thumbnailSize: Double

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(folder.lastPathComponent, systemImage: "folder")
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(folder.path)
                Spacer()
                Toggle("サブフォルダを含める", isOn: $recursive)
                    .toggleStyle(.checkbox)
                    .fixedSize()
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            Divider()
            // Reset the scan task, results, and scroll position when the scan scope changes.
            GridResults(folder: folder, recursive: recursive, thumbnailSize: $thumbnailSize)
                .id(folder)
                .id(recursive)
        }
    }
}

private struct GridResults: View {
    let folder: URL
    let recursive: Bool
    @Binding var thumbnailSize: Double
    @State private var loader = ThumbnailLoader()
    @State private var images: [URL] = []
    @State private var scanning = true
    @State private var scanError: String?
    @State private var failureCount = 0
    @State private var firstFailure: String?

    var body: some View {
        VStack(spacing: 0) {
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
            Group {
                if let scanError {
                    ContentUnavailableView("フォルダを読み込めません", systemImage: "folder.badge.questionmark",
                                           description: Text(scanError))
                } else if images.isEmpty && scanning {
                    ProgressView("画像を探しています…")
                } else if images.isEmpty && failureCount > 0 {
                    ContentUnavailableView("表示できる画像がありません", systemImage: "exclamationmark.triangle",
                                           description: Text("読み込めなかった項目があります。"))
                } else if images.isEmpty {
                    ContentUnavailableView("画像が見つかりません", systemImage: "photo.on.rectangle",
                                           description: Text("表示できる形式の画像がありません。"))
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbnailSize), spacing: 16)],
                                  spacing: 18) {
                            ForEach(images, id: \.self) { url in
                                ThumbnailCell(url: url, size: thumbnailSize, loader: loader)
                            }
                        }
                        .padding()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                if scanning {
                    ProgressView().controlSize(.small)
                }
                Text(scanning ? "走査中  \(images.count) 枚" : "\(images.count) 枚")
                    .monospacedDigit()
                Spacer()
                Slider(value: $thumbnailSize, in: 96...288, step: 16) {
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
            .foregroundStyle(.secondary)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .task { await scan() }
    }

    private func scan() async {
        images = []
        scanning = true
        scanError = nil
        failureCount = 0
        firstFailure = nil
        do {
            try await FolderScanner.scan(in: folder, recursive: recursive) { batch in
                guard !Task.isCancelled else { return }
                images.append(contentsOf: batch.images)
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
