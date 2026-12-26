import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationSplitView {
            List {
                Section("フォルダ") {
                    Label("未選択", systemImage: "folder")
                        .foregroundStyle(.secondary)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 160, ideal: 220, max: 360)
        } detail: {
            ContentUnavailableView {
                Label("フォルダを開いてください", systemImage: "photo.on.rectangle.angled")
            } description: {
                Text("フォルダ内の画像がここに表示されます。")
            }
            .frame(minWidth: 360, minHeight: 280)
        }
        .frame(minWidth: 560, minHeight: 360)
    }
}

#Preview {
    ContentView()
}
