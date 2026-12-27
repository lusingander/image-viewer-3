import SwiftUI

// Keep pending writes and their errors in the originating window across navigation.
@MainActor @Observable
final class TagEdits {
    private(set) var saving = false
    var failure: String?

    func save(for image: URL, change: @escaping @MainActor () async throws -> Void) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do { try await change() }
            catch { failure = "\(image.lastPathComponent)\n\(error.localizedDescription)" }
        }
    }
}

struct TagEditor: View {
    let image: URL?
    @Binding var adding: Bool
    @Environment(TagLibrary.self) private var library
    @Environment(FolderTags.self) private var folderTags
    @Environment(TagEdits.self) private var edits
    @State private var loadedImage: URL?
    @State private var attached: [String]?
    @State private var loadError: String?
    @State private var retry = 0

    private struct Request: Equatable {
        let image: URL?
        let revision: Int
        let retry: Int
        let ready: Bool
    }

    var body: some View {
        let tags = loadedImage == image ? attached : nil
        HStack(spacing: 8) {
            Image(systemName: "tag")
                .foregroundStyle(.secondary)
                .accessibilityLabel("タグ")
            if image != nil, let error = folderTags.loadError ?? (loadedImage == image ? loadError : nil) {
                Text("タグを読み込めません: \(error)")
                    .lineLimit(1)
                    .help(error)
                Button("再読み込み") {
                    if folderTags.loadError != nil {
                        folderTags.retry += 1
                    } else {
                        retry += 1
                    }
                }
            } else if let image, let tags {
                if tags.isEmpty {
                    Text("タグなし").foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(tags, id: \.self) { name in
                                chip(name, for: image)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .id(image)
                }
            }
            Spacer(minLength: 0)
            Button("タグを追加", systemImage: "plus") { adding = true }
                .labelStyle(.iconOnly)
                .help("タグを追加")
                .disabled(tags == nil || folderTags.names == nil)
                .popover(isPresented: $adding) {
                    if let image, let tags, let names = folderTags.names {
                        TagPicker(names: names, attached: Set(tags)) { name in
                            adding = false
                            edits.save(for: image) { [library, image] in
                                try await library.attach(name, to: image)
                            }
                        }
                    }
                }
        }
        .disabled(edits.saving)
        .frame(height: 36)
        .padding(.horizontal, 12)
        .background(.bar)
        .onChange(of: image) { adding = false }
        .task(id: Request(image: image, revision: library.revision,
                          retry: retry, ready: folderTags.names != nil)) {
            guard let image else {
                loadedImage = nil
                attached = nil
                loadError = nil
                return
            }
            guard folderTags.names != nil else { return }
            do {
                let names = try await library.tags(for: image)
                guard !Task.isCancelled else { return }
                attached = names
                loadError = nil
            } catch {
                guard !Task.isCancelled else { return }
                attached = nil
                loadError = error.localizedDescription
            }
            loadedImage = image
        }
    }

    private func chip(_ name: String, for image: URL) -> some View {
        HStack(spacing: 5) {
            Text(name)
                .lineLimit(1)
                .frame(maxWidth: 200)
                .help(name)
            Button {
                edits.save(for: image) { [library, image] in
                    try await library.detach(name, from: image)
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("「\(name)」を外す")
            .help("この画像から「\(name)」を外す")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary, in: Capsule())
    }
}

private struct TagPicker: View {
    let names: [String]
    let attached: Set<String>
    let add: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var input = ""

    private var name: String { AppDatabase.normalizedTagName(input) }
    private var canAdd: Bool { !name.isEmpty && !attached.contains(name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("タグを追加").font(.headline)
            HStack {
                TextField("タグ名", text: $input)
                    .focused($focused)
                    .onSubmit { if canAdd { add(name) } }
                Button("追加") { add(name) }
                    .disabled(!canAdd)
            }
            if !names.isEmpty {
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(names, id: \.self) { tag in
                            Button {
                                add(tag)
                            } label: {
                                HStack {
                                    Text(tag).lineLimit(1)
                                    Spacer()
                                    if attached.contains(tag) { Image(systemName: "checkmark") }
                                }
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .disabled(attached.contains(tag))
                            .help(tag)
                        }
                    }
                }
                .frame(height: min(CGFloat(names.count) * 28, 200))
            }
        }
        .padding()
        .frame(width: 280)
        .onAppear { focused = true }
        .onExitCommand { dismiss() }
    }
}
