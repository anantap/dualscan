import Foundation
import CoreGraphics

/// What you can correct, in steps, with the same steps and limits as Dual Scan server
/// (`SETTINGS` in its app.js), so a correction means the same on the Mac and the iPad.
struct Correction: Identifiable {
    enum Key: String { case cyan, magenta, yellow, density, temp, tint, exposure, contrast, black, white, saturation }
    enum Group: String, CaseIterable { case colour = "Colour", tone = "Tone" }

    let key: Key
    let label: String
    let group: Group
    let path: WritableKeyPath<EditSettings, Double>
    let range: ClosedRange<Double>
    var start = 0.0
    /// One step, in the edit's own numbers.
    let step: Double
    /// Shown in Dial view.
    var dial = true
    var id: Key { key }

    static let all: [Correction] = [
        .init(key: .cyan, label: "Cyan", group: .colour, path: \.cyan, range: -30...30, step: 1),
        .init(key: .magenta, label: "Magenta", group: .colour, path: \.magenta, range: -30...30, step: 1),
        .init(key: .yellow, label: "Yellow", group: .colour, path: \.yellow, range: -30...30, step: 1),
        .init(key: .density, label: "Density", group: .colour, path: \.density, range: -30...30, step: 1),
        .init(key: .temp, label: "Temperature", group: .colour, path: \.temp, range: -100...100, step: 5, dial: false),
        .init(key: .tint, label: "Tint", group: .colour, path: \.tint, range: -100...100, step: 5, dial: false),
        .init(key: .exposure, label: "Exposure", group: .tone, path: \.exposure, range: -100...100, step: 5, dial: false),
        .init(key: .contrast, label: "Contrast", group: .tone, path: \.contrast, range: 0...100, start: 30, step: 2),
        .init(key: .black, label: "Blacks", group: .tone, path: \.black, range: -50...50, step: 2),
        .init(key: .white, label: "Whites", group: .tone, path: \.white, range: -50...50, step: 2),
        .init(key: .saturation, label: "Saturation", group: .tone, path: \.saturation, range: 0...200, start: 100, step: 2),
    ]

    static func of(_ key: Key) -> Correction { all.first { $0.key == key }! }

    var steps: ClosedRange<Int> {
        Int(((range.lowerBound - start) / step).rounded(.up))...Int(((range.upperBound - start) / step).rounded(.down))
    }
    func steps(in e: EditSettings) -> Int { Int(((e[keyPath: path] - start) / step).rounded()) }

    static func signed(_ v: Int) -> String { v > 0 ? "+\(v)" : v < 0 ? "−\(-v)" : "0" }
}

/// Undo and redo for one frame's base edit.
struct EditHistory {
    private(set) var undo: [EditSettings] = []
    private(set) var redo: [EditSettings] = []
    private var group: String?
    private var last = Date.distantPast

    mutating func record(_ old: EditSettings, group: String?, now: Date = Date()) {
        redo = []
        let same = group != nil && group == self.group && now.timeIntervalSince(last) < 1
        self.group = group
        last = now
        if !same { undo.append(old) }
        if undo.count > 200 { undo.removeFirst() }
    }

    mutating func stepBack(from now: EditSettings) -> EditSettings? {
        guard let e = undo.popLast() else { return nil }
        redo.append(now); group = nil
        return e
    }

    mutating func stepForward(from now: EditSettings) -> EditSettings? {
        guard let e = redo.popLast() else { return nil }
        undo.append(now); group = nil
        return e
    }
}

/// How far the photo is enlarged, and moved from the middle.
struct PhotoZoom: Equatable {
    private(set) var scale: CGFloat = 1
    private(set) var offset: CGSize = .zero
    /// The photo at scale 1 and the window it's in, so its edges never come inside the window.
    @Uncompared var photo = CGSize.zero
    @Uncompared var window = CGSize.zero

    /// `at` is a point from the middle of the window; it stays under the pointer.
    mutating func zoom(to wanted: CGFloat, at p: CGPoint = .zero) {
        var z = min(6, max(1, wanted))
        if z < 1.05 { z = 1 }
        offset.width = p.x - (p.x - offset.width) * z / scale
        offset.height = p.y - (p.y - offset.height) * z / scale
        scale = z
        settle()
    }

    mutating func move(by d: CGSize) {
        offset.width += d.width
        offset.height += d.height
        settle()
    }

    private mutating func settle() {
        let x = max(0, (photo.width * scale - window.width) / 2), y = max(0, (photo.height * scale - window.height) / 2)
        offset.width = min(x, max(-x, offset.width))
        offset.height = min(y, max(-y, offset.height))
    }
}

/// A value that doesn't count when two zooms are compared.
@propertyWrapper
struct Uncompared<T>: Equatable {
    var wrappedValue: T
    static func == (a: Self, b: Self) -> Bool { true }
}
