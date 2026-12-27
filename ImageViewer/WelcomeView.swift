import SwiftUI

struct WelcomeView: View {
    let choose: () -> Void
    let open: (URL) -> Void
    @Environment(RecentFolders.self) private var history
    @State private var entries: [RecentFolder] = []
    @State private var failure: String?
    @State private var hovered: URL?

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                ContentUnavailableView {
                    Label("フォルダを開いてください", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("フォルダ内の画像がここに表示されます。")
                } actions: {
                    Button("フォルダを開く…", action: choose)
                        .buttonStyle(.borderedProminent)
                }
                if !entries.isEmpty {
                    recentFolders
                }
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(.horizontal)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .task(id: history.revision) {
            do {
                let result = try await history.entries()
                guard !Task.isCancelled else { return }
                entries = result
                failure = nil
            } catch {
                guard !Task.isCancelled else { return }
                failure = "履歴を読み込めません。\(error.localizedDescription)"
            }
        }
    }

    private var recentFolders: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("最近開いたフォルダ")
                .font(.headline)
                .padding(.horizontal, 8)
            Divider()
            ForEach(entries) { entry in
                Button {
                    open(entry.url)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                            .foregroundStyle(Color.accentColor)
                        Text(entry.url.lastPathComponent)
                        if let parent = entry.parent {
                            Text(parent)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(hovered == entry.url ? Color.primary.opacity(0.08) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(entry.url.path)
                .onHover { inside in hovered = inside ? entry.url : nil }
            }
            Button("履歴を消去") {
                Task {
                    do { try await history.clear() }
                    catch { failure = "履歴を消去できません。\(error.localizedDescription)" }
                }
            }
            .buttonStyle(.link)
            .controlSize(.small)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxWidth: 360)
        .padding(.horizontal, 20)
    }
}
