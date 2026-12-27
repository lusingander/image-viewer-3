import SwiftUI

struct DeleteTagSheet: View {
    let tag: Tag
    @Environment(TagLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var count: Int64?
    @State private var retry = 0
    @State private var saving = false
    @State private var stale = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("タグ「\(tag.name)」を削除しますか？")
                .font(.headline)
                .lineLimit(3)
                .help(tag.name)
            if stale {
                Text("タグが変更または削除されました。もう一度選択してください。").foregroundStyle(.red)
            } else if let failure {
                Text(failure).foregroundStyle(.red).textSelection(.enabled)
                Button("再読み込み") { retry += 1 }
            } else if let count {
                Text("すべてのフォルダで、\(count) 枚の画像からこのタグが外れます。画像ファイルは削除されません。")
                Text("この操作は取り消せません。").foregroundStyle(.secondary)
            } else {
                ProgressView("画像の枚数を確認中…").controlSize(.small)
            }
            HStack {
                Spacer()
                Button("キャンセル", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("削除", role: .destructive, action: delete)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(count == nil || stale)
            }
        }
        .padding(20)
        .frame(width: 380)
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .onReceive(library.changes) { change in
            if change.id == tag.id, !saving { stale = true }
        }
        .task(id: retry) {
            failure = nil
            do {
                count = try await library.imageCount(for: tag)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func delete() {
        guard let count, !saving, !stale else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await library.delete(tag, expectedCount: count)
                dismiss()
            } catch {
                self.count = nil
                failure = error.localizedDescription
            }
        }
    }
}
