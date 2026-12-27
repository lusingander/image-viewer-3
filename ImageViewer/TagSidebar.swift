import SwiftUI

struct TagSidebar: View {
    @Binding var selection: Set<String>
    @Environment(FolderTags.self) private var tags
    @Environment(\.defaultMinListRowHeight) private var rowHeight
    @State private var hovered: String?

    // Keep an active condition removable even after its last image loses the tag.
    private var names: [String] {
        let available = tags.names ?? []
        let missing = selection.subtracting(available)
        guard !missing.isEmpty else { return available }
        return (available + missing).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        let empty = tags.names?.isEmpty == true && selection.isEmpty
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
                        } else if tags.names == nil {
                            ProgressView().controlSize(.small)
                        }
                        ForEach(names, id: \.self) { name in
                            row(name)
                        }
                    }
                    .padding(.horizontal, 9)
                }
            }
        }
        .frame(minHeight: empty ? rowHeight : 90, idealHeight: empty ? rowHeight : 200,
               maxHeight: empty ? rowHeight : .infinity)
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
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: rowHeight)
    }

    private func row(_ name: String) -> some View {
        let checked = Binding(
            get: { selection.contains(name) },
            set: { enabled in
                if enabled { selection.insert(name) }
                else { selection.remove(name) }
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
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
                if checked.wrappedValue {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .frame(minHeight: rowHeight)
            .background(hovered == name ? Color.primary.opacity(0.07) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .onHover { inside in hovered = inside ? name : nil }
        .accessibilityRepresentation {
            Toggle(name, isOn: checked).toggleStyle(.checkbox)
        }
    }
}
