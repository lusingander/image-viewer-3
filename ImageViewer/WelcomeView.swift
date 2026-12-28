import SwiftUI

struct WelcomeView: View {
    let folders: FolderActions
    let remove: (URL) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 16) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Button("フォルダを開く…", action: folders.choose)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .help("フォルダを開く（⌘O）")
                }
                if !folders.entries.isEmpty {
                    recentFolders
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }

    private var recentFolders: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("最近開いたフォルダ")
                    .font(.headline)
                Spacer()
                Menu {
                    Button("履歴をすべて消去", role: .destructive, action: folders.clearHistory)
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
            ForEach(folders.entries) { entry in
                RecentFolderRow(entry: entry, open: folders.open) { remove(entry.url) }
            }
        }
        .frame(maxWidth: 360)
        .padding(.horizontal, 20)
    }
}

private struct RecentFolderRow: View {
    let entry: RecentFolder
    let open: (URL) -> Void
    let remove: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 0) {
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
                .contentShape(Rectangle())
            }
            .help(entry.url.path)

            Button(action: remove) {
                Label("履歴から削除", systemImage: "xmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 28)
                    .contentShape(Rectangle())
            }
            .help("履歴から削除")
            .opacity(hovered ? 1 : 0)
            .disabled(!hovered)
        }
        .buttonStyle(.plain)
        .background(hovered ? Color.primary.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .contextMenu {
            Button("履歴から削除", role: .destructive, action: remove)
        }
    }
}
