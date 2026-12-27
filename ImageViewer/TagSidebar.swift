import SwiftUI

struct TagSidebar: View {
    @Binding var selection: [Tag.ID: Tag]
    @Environment(FolderTags.self) private var tags
    @Environment(\.defaultMinListRowHeight) private var rowHeight
    @State private var managing = false
    @State private var renaming: Tag?
    @State private var deleting: Tag?
    @State private var hovered: Tag.ID?

    // Keep an active condition removable even after its last image loses the tag.
    private var rows: [Tag] {
        let available = tags.items ?? []
        guard !selection.isEmpty else { return available }
        let visible = Set(available.map(\.id))
        let missing = selection.values.filter { !visible.contains($0.id) }
        return missing.isEmpty ? available : (available + missing).sorted(by: Tag.byName)
    }

    var body: some View {
        let empty = tags.items?.isEmpty == true && selection.isEmpty
        VStack(spacing: 0) {
            header
            if !empty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if let error = tags.loadError {
                            VStack(alignment: .leading) {
                                Label("タグを読み込めません", systemImage: "exclamationmark.triangle")
                                Text(error).font(.caption).textSelection(.enabled)
                                Button("再読み込み") { tags.retry += 1 }
                            }
                            .padding(.bottom, 6)
                        } else if tags.items == nil {
                            ProgressView().controlSize(.small)
                        }
                        ForEach(rows) { tag in
                            row(tag)
                        }
                    }
                    .padding(.horizontal, 9)
                }
            }
        }
        .frame(minHeight: empty ? rowHeight : 90, idealHeight: empty ? rowHeight : 200,
               maxHeight: empty ? rowHeight : .infinity)
        .sheet(isPresented: $managing) { TagManager() }
        .sheet(item: $renaming) { tag in
            RenameTagSheet(tag: tag)
        }
        .sheet(item: $deleting) { tag in
            DeleteTagSheet(tag: tag)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("タグ").bold()
            Spacer(minLength: 0)
            if !selection.isEmpty {
                Text("\(selection.count)件選択中").monospacedDigit()
                Button("タグの絞り込みを解除", systemImage: "xmark.circle.fill") {
                    selection.removeAll()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("タグの絞り込みを解除")
            }
            Menu {
                Button("タグを管理…") { managing = true }
            } label: {
                Label("タグの操作", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("タグの操作")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: rowHeight)
    }

    private func row(_ tag: Tag) -> some View {
        let checked = Binding(
            get: { selection[tag.id] != nil },
            set: { enabled in
                selection[tag.id] = enabled ? tag : nil
            }
        )
        return Button {
            checked.wrappedValue.toggle()
        } label: {
            HStack(spacing: 7) {
                // Match the space reserved for the root folder's disclosure indicator.
                Image(systemName: "tag")
                    .foregroundStyle(checked.wrappedValue ? Color.accentColor : .secondary)
                    .frame(width: 20)
                    .padding(.leading, 12)
                Text(tag.name).lineLimit(1)
                Spacer(minLength: 0)
                if checked.wrappedValue {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .frame(minHeight: rowHeight)
            .background(hovered == tag.id ? Color.primary.opacity(0.07) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("名前を変更…") { renaming = tag }
            Divider()
            Button("タグを削除…", role: .destructive) { deleting = tag }
        }
        .help(tag.name)
        .onHover { inside in hovered = inside ? tag.id : nil }
        .accessibilityRepresentation {
            Toggle(tag.name, isOn: checked).toggleStyle(.checkbox)
        }
    }
}
