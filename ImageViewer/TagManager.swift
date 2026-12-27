import SwiftUI

struct TagManager: View {
    @Environment(TagLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var usages: [TagUsage]?
    @State private var search = ""
    @State private var selection: Tag.ID?
    @State private var renaming: Tag?
    @State private var deleting: Tag?
    @State private var failure: String?
    @State private var retry = 0

    private var results: [TagUsage] {
        guard let usages else { return [] }
        return search.isEmpty ? usages : usages.filter { $0.tag.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        let rows = results
        let selected = rows.first { $0.id == selection }?.tag
        VStack(alignment: .leading, spacing: 12) {
            Text("タグを管理").font(.headline)
            Text("未使用のタグを含む、すべてのフォルダのタグを表示します。")
                .foregroundStyle(.secondary)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("タグを検索", text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button("検索を解除", systemImage: "xmark.circle.fill") { search = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(6)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
            Table(rows, selection: $selection) {
                TableColumn("タグ名") { usage in
                    Text(usage.tag.name).lineLimit(1).help(usage.tag.name)
                }
                TableColumn("画像数") { usage in
                    Text(usage.imageCount, format: .number)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 80, ideal: 95, max: 140)
            }
            .overlay {
                if let failure {
                    VStack(spacing: 8) {
                        Label("タグを読み込めません", systemImage: "exclamationmark.triangle")
                        Text(failure).textSelection(.enabled)
                        Button("再読み込み") { retry += 1 }
                    }
                    .padding()
                } else if usages == nil {
                    ProgressView()
                } else if rows.isEmpty {
                    Text(search.isEmpty ? "登録されたタグはありません" : "一致するタグはありません")
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Group {
                    Button("名前を変更…") { renaming = selected }
                    Button("タグを削除…", role: .destructive) { deleting = selected }
                }
                .disabled(selected == nil)
                Spacer()
                Button("完了") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 420, idealWidth: 480, minHeight: 320, idealHeight: 440)
        .sheet(item: $renaming) { tag in
            RenameTagSheet(tag: tag)
        }
        .sheet(item: $deleting) { tag in
            DeleteTagSheet(tag: tag)
        }
        .onChange(of: selected) {
            if selected == nil { selection = nil }
        }
        .onReceive(library.changes) { change in
            if case .deleted(let id) = change, selection == id { selection = nil }
        }
        .task(id: [library.revision, retry]) {
            failure = nil
            do {
                let result = try await library.tagUsages()
                guard !Task.isCancelled else { return }
                usages = result
            } catch {
                guard !Task.isCancelled else { return }
                usages = nil
                failure = error.localizedDescription
            }
        }
    }
}
