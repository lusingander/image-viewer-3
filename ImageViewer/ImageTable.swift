import SwiftUI

struct ImageTable: View {
    let files: [ImageFile]
    let menus: FileMenus
    @Binding var selection: URL?
    @Binding var sort: ImageSort
    @Binding var columns: TableColumnCustomization<ImageFile>
    let open: (URL) -> Void

    var body: some View {
        Table(files, selection: $selection, sortOrder: Binding(
            get: { [sort] },
            set: { if let first = $0.first { sort = first } }
        ), columnCustomization: $columns) {
            TableColumn("ファイル名", sortUsing: ImageSort(field: .name)) { file in
                Text(file.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.url.path)
            }
            .width(min: 90, ideal: 240)
            .customizationID("name")
            TableColumn("フォルダ", sortUsing: ImageSort(field: .folder)) { file in
                Text(file.folderPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.url.deletingLastPathComponent().path)
            }
            .width(min: 90, ideal: 200)
            .customizationID("folder")
            TableColumn("作成日時", sortUsing: ImageSort(field: .created)) { file in
                if let created = file.created {
                    Text(created, format: .dateTime.year().month(.twoDigits).day().hour().minute().second())
                        .monospacedDigit()
                        .lineLimit(1)
                } else {
                    Text("—")
                }
            }
            .width(min: 155, ideal: 180)
            .customizationID("created")
        }
        .contextMenu(forSelectionType: URL.self) { ids in
            if let id = ids.first { menus.image(id, open: open) }
        } primaryAction: { ids in
            if let id = ids.first { open(id) }
        }
    }
}
