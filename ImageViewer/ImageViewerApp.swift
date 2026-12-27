import SwiftUI

@main
struct ImageViewerApp: App {
    @State private var tags = TagLibrary(url: TagStore.defaultURL)

    var body: some Scene {
        WindowGroup("画像ビューア") {
            ContentView()
                .environment(tags)
        }
        .defaultSize(width: 1000, height: 680)
    }
}
