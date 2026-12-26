import SwiftUI

struct TagSidebar: View {
    @Environment(TagLibrary.self) private var library

    var body: some View {
        List {
            Section("タグ") {
                if let error = library.loadError {
                    Label("タグを読み込めません", systemImage: "exclamationmark.triangle")
                    Text(error).font(.caption).textSelection(.enabled)
                    Button("再読み込み") { Task { await library.load() } }
                } else if let names = library.names {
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
