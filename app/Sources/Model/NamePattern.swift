import Foundation

/// A file-name pattern like VueScan's: any text with one number followed by `+`,
/// e.g. `2026-11-29-0001+`. The number is the next frame's; it counts up by one
/// for each frame and keeps at least its padding.
struct NamePattern: Equatable {
    let text: String
    private let prefix: String
    private let number: Int
    private let width: Int
    private let suffix: String

    init?(_ text: String) {
        // A name, not a path: no folders, nothing hidden.
        guard !text.contains("/"), !text.contains(":"), !text.hasPrefix(".") else { return nil }
        let matches = text.matches(of: try! Regex(#"\d+\+"#))
        guard matches.count == 1, let m = matches.first else { return nil }
        let digits = text[m.range].dropLast()
        guard digits.count <= 9, let n = Int(digits) else { return nil }
        self.text = text
        prefix = String(text[..<m.range.lowerBound])
        number = n
        width = digits.count
        suffix = String(text[m.range.upperBound...])
    }

    private init(prefix: String, number: Int, width: Int, suffix: String) {
        self.prefix = prefix; self.number = number; self.width = width; self.suffix = suffix
        text = prefix + Self.padded(number, width) + "+" + suffix
    }

    private static func padded(_ n: Int, _ width: Int) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, width - s.count)) + s
    }

    /// The name the next frame gets.
    var next: String { prefix + Self.padded(number, width) + suffix }

    func advanced() -> NamePattern {
        NamePattern(prefix: prefix, number: number + 1, width: width, suffix: suffix)
    }

    /// Moves past names that are already taken.
    func skipping(_ taken: Set<String>) -> NamePattern {
        var p = self
        while taken.contains(p.next) { p = p.advanced() }
        return p
    }

    /// A pattern that begins with a date gets this date instead (`day` is YYYY-MM-DD).
    func withDate(_ day: String) -> NamePattern {
        guard let m = text.prefixMatch(of: try! Regex(#"\d{4}-\d{2}-\d{2}"#)) else { return self }
        return NamePattern(day + text[m.range.upperBound...]) ?? self
    }

    static func defaultPattern(day: String) -> NamePattern { NamePattern("\(day)-0001+")! }
}
