import SwiftUI

struct RenameTagSheet: View {
    let tag: Tag
    @Environment(TagLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var input: String
    @State private var saving = false
    @State private var failure: String?

    init(tag: Tag) {
        self.tag = tag
        _input = State(initialValue: tag.name)
    }

    private var canSave: Bool {
        guard !saving, let name = normalizedTagName(input) else { return false }
        return name != tag.name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("タグの名前を変更").font(.headline)
            TextField("タグ名", text: $input)
                .focused($focused)
                .onSubmit(save)
                .onChange(of: input) { failure = nil }
            Text("すべてのフォルダに反映されます。")
                .foregroundStyle(.secondary)
            if let failure {
                Text(failure).foregroundStyle(.red).textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button("キャンセル", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("変更", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 360)
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .onAppear { focused = true }
    }

    private func save() {
        guard canSave else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await library.rename(tag, to: input)
                dismiss()
            } catch {
                failure = error.localizedDescription
                focused = true
            }
        }
    }
}
