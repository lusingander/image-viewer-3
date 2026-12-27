import Foundation

extension URL {
    func pathRelativeToFolder(_ root: URL) -> String? {
        let base = root.standardizedFileURL.pathComponents
        let components = standardizedFileURL.pathComponents
        guard components.starts(with: base) else { return nil }
        let relative = components.dropFirst(base.count)
        return relative.isEmpty ? "." : relative.joined(separator: "/")
    }
}
