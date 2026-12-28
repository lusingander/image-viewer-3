import SwiftUI

struct FolderRow: View {
    let folder: URL
    @State private var expanded: Bool
    @State private var children: [URL]?
    @State private var failure: String?

    init(folder: URL, initiallyExpanded: Bool = false) {
        self.folder = folder
        _expanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        if children?.isEmpty == true {
            label
                .tag(folder)
                .listRowInsets(.vertical, 0)
        } else {
            DisclosureGroup(isExpanded: $expanded) {
                if let children {
                    ForEach(children, id: \.self) { child in
                        FolderRow(folder: child)
                    }
                } else if let failure {
                    VStack(alignment: .leading) {
                        Text(failure)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("再読み込み", systemImage: "arrow.clockwise") {
                            self.failure = nil
                        }
                    }
                } else if expanded {
                    ProgressView("読み込み中…")
                        .controlSize(.small)
                        .task { await loadChildren() }
                }
            } label: {
                label
            }
            .tag(folder)
            .listRowInsets(.vertical, 0)
        }
    }

    private var label: some View {
        Label {
            Text(folder.lastPathComponent)
                .font(.system(size: 12))
                .fontWeight(.regular)
        } icon: {
            Image(systemName: "folder")
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
        }
        .labelReservedIconWidth(20)
        .labelIconToTitleSpacing(4)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(folder.path)
    }

    private func loadChildren() async {
        do {
            let result = try await FolderScanner.subfolders(in: folder)
            guard !Task.isCancelled else { return }
            children = result
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
    }
}
