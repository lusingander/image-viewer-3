import Foundation

private struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private func elapsed(_ start: ContinuousClock.Instant) -> Double {
    let parts = start.duration(to: .now).components
    return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
}

private func memoryMiB() throws -> (resident: Double, peak: Double) {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    guard status == KERN_SUCCESS else { throw Failure("task_info: \(status)") }
    return (Double(info.resident_size) / 1_048_576, Double(info.resident_size_max) / 1_048_576)
}

@main @MainActor
struct Measure {
    static func main() async {
        do {
            let args = CommandLine.arguments
            if args.count == 2, args[1] == "generate" {
                for fixture in Fixture.allCases {
                    print("\(fixture.rawValue) を生成中…")
                    try await fixture.generate()
                }
            } else if args.count == 3, let fixture = Fixture(rawValue: args[1]) {
                try await run(fixture, round: args[2])
            } else {
                throw Failure("scripts/benchmark.sh generate | run を使用してください。")
            }
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func run(_ fixture: Fixture, round: String) async throws {
        let root = fixture.root
        guard FileManager.default.fileExists(atPath: fixture.database.path) else {
            throw Failure("\(fixture.rawValue) の計測用 DB がありません。先に generate を実行してください。")
        }
        var list = ImageList()
        var batches = 0
        var first = 0.0
        var merge = 0.0
        let start = ContinuousClock.now
        try await FolderScanner.scan(in: root, recursive: true) { batch in
            if let failure = batch.firstFailure { throw Failure(failure) }
            if batches == 0 { first = elapsed(start) }
            batches += 1
            let update = ContinuousClock.now
            list = try await list.updating(with: batch.images, sort: ImageSort(field: .name))
            merge += elapsed(update)
        }
        let scan = elapsed(start)
        let scanMemory = try memoryMiB()
        guard list.files.count == fixture.count else {
            throw Failure("\(fixture.rawValue) の画像数が不正です（\(list.files.count) 枚）。")
        }

        let sortStart = ContinuousClock.now
        let sorted = try await list.updating(sort: ImageSort(field: .folder, order: .reverse))
        let sort = elapsed(sortStart)
        guard sorted.files.count == fixture.count else { throw Failure("並べ替え後の枚数が不正です。") }

        let filenameStart = ContinuousClock.now
        let matches = try await list.filtered(filename: "MATCH", paths: nil)
        let filename = elapsed(filenameStart)
        guard matches.files.count == fixture.count / 10 else { throw Failure("ファイル名検索の件数が不正です。") }

        let store = AppDatabase(url: fixture.database)
        let ids = try await store.tags(in: root, recursive: true).filter { ["A", "B"].contains($0.name) }.map(\.id)
        guard ids.count == 2 else { throw Failure("計測用のタグがありません。") }
        let tagStart = ContinuousClock.now
        let paths = try await store.paths(matchingAll: Set(ids), in: root, recursive: true)
        let query = elapsed(tagStart)
        let tagged = try await list.filtered(filename: "", paths: paths)
        let tags = elapsed(tagStart)
        guard paths.count == fixture.count / 20, tagged.files.count == paths.count else {
            throw Failure("タグ検索の件数が不正です。計測用 DB と画像の場所を確認してください。")
        }
        let peak = try memoryMiB().peak
        let cancel = try await cancellation(in: root)
        let values = [first, scan, merge, sort, filename, tags, query, scanMemory.resident, scanMemory.peak, peak, cancel]
        let fields = values.map { String(format: "%.2f", $0) }.joined(separator: ",")
        print("\(fixture.rawValue),\(round),\(list.files.count),\(batches),\(fields)")
    }

    // Cancel during an independent scan, including time spent inside directory enumeration.
    static func cancellation(in root: URL) async throws -> Double {
        let scan = Task {
            try await FolderScanner.scan(in: root, recursive: true) { batch in
                if let failure = batch.firstFailure { throw Failure(failure) }
            }
        }
        try await Task.sleep(for: .milliseconds(10))
        let request = ContinuousClock.now
        scan.cancel()
        do {
            try await scan.value
            throw Failure("キャンセル前に走査が終了しました。")
        } catch is CancellationError {
            return elapsed(request)
        }
    }
}
