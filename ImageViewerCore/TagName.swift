import Foundation

struct Tag: Identifiable, Equatable {
    let id: Int64
    let name: String

    static func byName(_ a: Tag, _ b: Tag) -> Bool {
        a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}

func normalizedTagName(_ input: String) -> String? {
    let name = input.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    guard !name.isEmpty, !name.utf8.contains(0) else { return nil }
    return name
}
