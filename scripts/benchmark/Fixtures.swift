import Foundation

enum Fixture: String, CaseIterable {
    case flat10k, flat50k, nested50k

    var count: Int { self == .flat10k ? 10_000 : 50_000 }
    var root: URL { URL(filePath: "build/benchmark/\(rawValue)").absoluteURL }
    var database: URL { root.appendingPathExtension("sqlite3") }

    private var samples: [String] {
        switch self {
        case .flat10k: ["暖色/03-太陽.jpg", "暖色/04-花.png"]
        case .flat50k: ["01-丸.jpg", "02-ひし形.png"]
        case .nested50k: ["寒色/05-六角形.gif", "寒色/夜/06-星.png"]
        }
    }

    func generate() async throws {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: root.path), !manager.fileExists(atPath: database.path) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: root])
        }
        let store = AppDatabase(url: database)
        let sources = samples.map { URL(filePath: "test-images/\($0)") }
        let groups = self == .nested50k ? 100 : 1
        for group in 0..<groups {
            let folder = groups == 1 ? root : root.appending(path: "group-\(group)")
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            for index in 0..<(count / groups) {
                let number = index * groups + group
                let source = sources[index % sources.count]
                let prefix = number.isMultiple(of: 10) ? "match" : "photo"
                let file = folder.appending(path: "\(prefix)-\(number).\(source.pathExtension)")
                try manager.copyItem(at: source, to: file)
                if number.isMultiple(of: 5) { try await store.attach("A", to: file) }
                if number.isMultiple(of: 4) { try await store.attach("B", to: file) }
            }
        }
    }
}
