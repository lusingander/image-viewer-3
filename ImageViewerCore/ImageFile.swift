import Foundation

struct ImageFile: Identifiable, Sendable {
    let url: URL
    let name: String
    let folderPath: String
    let created: Date?

    var id: URL { url }

    init(url: URL, folderPath: String, created: Date?) {
        self.url = url
        name = url.lastPathComponent
        self.folderPath = folderPath
        self.created = created
    }
}

struct ImageSort: SortComparator {
    enum Field: Hashable { case name, folder, created }

    let field: Field
    var order: SortOrder = .forward

    func compare(_ lhs: ImageFile, _ rhs: ImageFile) -> ComparisonResult {
        if field == .created {
            switch (lhs.created, rhs.created) {
            case (nil, .some): return .orderedDescending
            case (.some, nil): return .orderedAscending
            case let (a?, b?) where a != b:
                return order == .forward ? a.compare(b) : b.compare(a)
            default: break
            }
        }
        let (a, b) = order == .forward ? (lhs, rhs) : (rhs, lhs)
        if field == .folder, a.folderPath != b.folderPath {
            let byFolder = a.folderPath.localizedStandardCompare(b.folderPath)
            if byFolder != .orderedSame { return byFolder }
        }
        let byName = a.name.localizedStandardCompare(b.name)
        if byName != .orderedSame { return byName }
        return a.url.path.compare(b.url.path, options: .literal)
    }
}

struct ImageList: Sendable {
    private(set) var files: [ImageFile] = []
    private(set) var sort = ImageSort(field: .name)

    // nil means no tag restriction. An empty set means no paths matched.
    @concurrent
    func filtered(filename: String, paths: Set<String>?) async throws -> ImageList {
        guard !filename.isEmpty || paths != nil else { return self }
        if paths?.isEmpty == true {
            try Task.checkCancellation()
            return ImageList(files: [], sort: sort)
        }
        let matches = try files.filter { file in
            try Task.checkCancellation()
            if let paths {
                // Hash native UTF-8 instead of the bridged string returned by URL.path.
                let path = String(decoding: file.url.path.utf8, as: UTF8.self)
                guard paths.contains(path) else { return false }
            }
            return filename.isEmpty || file.name.range(of: filename, options: .caseInsensitive) != nil
        }
        return ImageList(files: matches, sort: sort)
    }

    // Insert each new run at its sorted position without comparing all existing names again.
    @concurrent
    func updating(with batch: [ImageFile] = [], sort: ImageSort) async throws -> ImageList {
        try Task.checkCancellation()
        func before(_ a: ImageFile, _ b: ImageFile) throws -> Bool {
            try Task.checkCancellation()
            return sort.compare(a, b) == .orderedAscending
        }
        if files.isEmpty || self.sort != sort {
            return try ImageList(files: (files + batch).sorted(by: before), sort: sort)
        }
        if batch.isEmpty { return self }

        var merged: [ImageFile] = []
        merged.reserveCapacity(files.count + batch.count)
        var start = 0
        for file in try batch.sorted(by: before) {
            var low = start
            var high = files.count
            while low < high {
                let mid = (low + high) / 2
                if try before(files[mid], file) { low = mid + 1 }
                else { high = mid }
            }
            merged.append(contentsOf: files[start..<low])
            merged.append(file)
            start = low
        }
        merged.append(contentsOf: files[start...])
        return ImageList(files: merged, sort: sort)
    }

    func position(of id: URL) -> Position? {
        guard let index = files.firstIndex(where: { $0.id == id }) else { return nil }
        return position(at: index)
    }

    func position(at index: Int) -> Position? {
        guard files.indices.contains(index) else { return nil }
        return Position(
            file: files[index], index: index, count: files.count,
            previous: index > 0 ? files[index - 1].id : nil,
            next: index + 1 < files.count ? files[index + 1].id : nil
        )
    }

    struct Position {
        let file: ImageFile
        let index: Int
        var number: Int { index + 1 }
        let count: Int
        let previous: URL?
        let next: URL?
    }
}
