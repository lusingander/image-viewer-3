import Foundation

func normalizedTagName(_ input: String) -> String? {
    let name = input.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    guard !name.isEmpty, !name.utf8.contains(0) else { return nil }
    return name
}
