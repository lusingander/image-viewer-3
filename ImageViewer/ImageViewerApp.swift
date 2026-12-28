import SwiftUI

@main
struct ImageViewerApp: App {
    @State private var tags: TagLibrary
    @State private var recentFolders: RecentFolders

    init() {
        let database = AppDatabase(url: AppDatabase.defaultURL)
        _tags = State(initialValue: TagLibrary(database: database))
        _recentFolders = State(initialValue: RecentFolders(database: database))
    }

    var body: some Scene {
        WindowGroup("ImageViewer3") {
            ContentView()
                .environment(tags)
                .environment(recentFolders)
        }
        .defaultSize(width: 1000, height: 680)
        .commands { ImageViewerCommands() }
    }
}
