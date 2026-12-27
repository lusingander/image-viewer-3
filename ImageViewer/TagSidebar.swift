import SwiftUI

struct TagSidebar: View {
    @Binding var selection: Set<String>
    @Environment(FolderTags.self) private var tags

    // Keep an active condition removable even after its last image loses the tag.
    private var names: [String] {
        let available = tags.names ?? []
        let missing = selection.subtracting(available)
        guard !missing.isEmpty else { return available }
        return (available + missing).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                if let error = tags.loadError {
                    Label("タグを読み込めません", systemImage: "exclamationmark.triangle")
                    Text(error).font(.caption).textSelection(.enabled)
                    Button("再読み込み") { tags.retry += 1 }
                } else if tags.names == nil {
                    ProgressView().controlSize(.small)
                } else if tags.names?.isEmpty == true && selection.isEmpty {
                    Text("タグはありません").foregroundStyle(.secondary)
                }
                ForEach(names, id: \.self) { name in
                    Toggle(isOn: Binding(
                        get: { selection.contains(name) },
                        set: { checked in
                            if checked { selection.insert(name) }
                            else { selection.remove(name) }
                        }
                    )) {
                        Text(name).lineLimit(1)
                    }
                    .toggleStyle(.checkbox)
                    .help(name)
                }
            } header: {
                HStack {
                    Text("タグ")
                    Spacer()
                    if !selection.isEmpty {
                        Button("解除") { selection.removeAll() }
                            .buttonStyle(.borderless)
                            .help("タグの絞り込みを解除")
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }
}
