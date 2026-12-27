import SwiftUI

struct TagSidebar: View {
    @Environment(FolderTags.self) private var tags

    var body: some View {
        List {
            Section("タグ") {
                if let error = tags.loadError {
                    Label("タグを読み込めません", systemImage: "exclamationmark.triangle")
                    Text(error).font(.caption).textSelection(.enabled)
                    Button("再読み込み") { tags.retry += 1 }
                } else if let names = tags.names {
                    if names.isEmpty {
                        Text("タグはありません").foregroundStyle(.secondary)
                    }
                    ForEach(names, id: \.self) { name in
                        Label(name, systemImage: "tag")
                            .lineLimit(1)
                            .help(name)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .listStyle(.sidebar)
    }
}
