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
    @Environment(\.isEnabled) private var enabled
    @Environment(TagLibrary.self) private var library
    @Environment(FolderTags.self) private var folderTags
    @Environment(TagEdits.self) private var edits
    @State private var loadedImage: URL?
    @State private var attached: [Tag]?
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
                .accessibilityLabel(tags?.isEmpty == true ? "タグなし" : "タグ")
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
            } else if let image, let tags, !tags.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(tags) { tag in
                            chip(tag, for: image)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .id(image)
            }
            Spacer(minLength: 0)
            addButton(tags: tags)
        }
        .disabled(edits.saving)
        .frame(height: 36)
        .padding(.horizontal, 12)
        .background(.bar)
        .onChange(of: tags != nil && folderTags.items != nil ? image : nil) { adding = false }
        .task(id: Request(image: image, revision: library.revision,
                          retry: retry, ready: folderTags.items != nil)) {
            guard let image else {
                loadedImage = nil
                attached = nil
                loadError = nil
                return
            }
            guard folderTags.items != nil else { return }
            do {
                let result = try await library.tags(for: image)
                guard !Task.isCancelled else { return }
                attached = result
                loadError = nil
            } catch {
                guard !Task.isCancelled else { return }
                attached = nil
                loadError = error.localizedDescription
            }
            loadedImage = image
        }
    }

    @ViewBuilder
    private func addButton(tags: [Tag]?) -> some View {
        let button = Button("タグを追加", systemImage: "plus") { adding = true }
            .labelStyle(.iconOnly)
            .help("タグを追加（⌘T）")
        if let image, let tags, let candidates = folderTags.items {
            // The hidden list editor stays mounted while viewing an image.
            button
                .focusedSceneValue(\.tagAddition, enabled && !edits.saving ? $adding : nil)
                .popover(isPresented: $adding) {
                    TagPicker(candidates: candidates, attached: Set(tags.map(\.name))) { name, id in
                        adding = false
                        edits.save(for: image) { [library, image] in
                            try await library.attach(name, to: image, existingID: id)
                        }
                    }
                }
        } else {
            button.disabled(true)
        }
    }

    private func chip(_ tag: Tag, for image: URL) -> some View {
        HStack(spacing: 5) {
            Text(tag.name)
                .lineLimit(1)
                .frame(maxWidth: 200)
                .help(tag.name)
            Button {
                edits.save(for: image) { [library, image] in
                    try await library.detach(tag, from: image)
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("「\(tag.name)」を外す")
            .help("この画像から「\(tag.name)」を外す")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary, in: Capsule())
    }
}

private struct TagPicker: View {
    let candidates: [Tag]
    let attached: Set<String>
    let add: (String, Tag.ID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var input = ""

    private var newName: String? {
        guard let name = normalizedTagName(input), !attached.contains(name) else { return nil }
        return name
    }

    private func submit() {
        if let newName { add(newName, nil) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("タグを追加").font(.headline)
            HStack {
                TextField("タグ名", text: $input)
                    .focused($focused)
                    .onSubmit(submit)
                Button("追加", action: submit)
                    .disabled(newName == nil)
            }
            if !candidates.isEmpty {
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(candidates) { tag in
                            Button {
                                add(tag.name, tag.id)
                            } label: {
                                HStack {
                                    Text(tag.name).lineLimit(1)
                                    Spacer()
                                    if attached.contains(tag.name) { Image(systemName: "checkmark") }
                                }
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .disabled(attached.contains(tag.name))
                            .help(tag.name)
                        }
                    }
                }
                .frame(height: min(CGFloat(candidates.count) * 28, 200))
            }
        }
        .padding()
        .frame(width: 280)
        .onAppear { focused = true }
        .onExitCommand { dismiss() }
    }
}
