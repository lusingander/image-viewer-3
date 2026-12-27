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
                VStack(spacing: 16) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Button("フォルダを開く…", action: choose)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut("o")
                        .help("フォルダを開く（⌘O）")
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
            HStack {
                Text("最近開いたフォルダ")
                    .font(.headline)
                Spacer()
                Menu {
                    Button("履歴を消去", role: .destructive) {
                        Task {
                            do { try await history.clear() }
                            catch { failure = "履歴を消去できません。\(error.localizedDescription)" }
                        }
                    }
                } label: {
                    Label("履歴の操作", systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("履歴の操作")
            }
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
        }
        .frame(maxWidth: 360)
        .padding(.horizontal, 20)
    }
}
