import Foundation

/// The Dial's buttons, in the layout chosen for Dual Scan server ("C, with hold").
enum DialButton: CaseIterable {
    case topLeft, topMiddle, topRight, leftUpper, leftLower, rightUpper, rightLower

    var isLeftSide: Bool { self == .leftUpper || self == .leftLower }

    /// What a short press does. The middle one waits for a second press first: that scans.
    var pressed: Action {
        switch self {
        case .topLeft: return .previous
        case .topMiddle: return .queue
        case .topRight: return .next
        case .leftUpper: return .setting(-1)
        case .leftLower: return .setting(1)
        case .rightUpper: return .undo
        case .rightLower: return .redo
        }
    }

    var held: Action? {
        switch self {
        case .topRight: return .eject
        case .rightUpper: return .reset
        case .rightLower: return .takePrevious
        default: return nil
        }
    }
}

/// Buttons and knob in, actions out; the same rules as `Gestures` in the server's dial.py.
/// `now` is in seconds, so the checks needn't wait. Holding the knob while turning looks the
/// same as turning it, so zooming is holding a left side button and turning.
struct DialGestures {
    static let hold = 0.6, double = 0.35

    /// When a button went down, or nil once that press is used.
    private var down: [DialButton: TimeInterval?] = [:]
    /// When the middle button's first press becomes a single one.
    private var single: TimeInterval?

    mutating func press(_ b: DialButton, _ now: TimeInterval) -> [Action] {
        var out = tick(now)
        if b == .topMiddle, single != nil {
            single = nil
            down.updateValue(nil, forKey: b)
            out.append(.scan)
        } else {
            down.updateValue(now, forKey: b)
        }
        return out
    }

    mutating func release(_ b: DialButton, _ now: TimeInterval) -> [Action] {
        var out = tick(now)
        guard let entry = down.removeValue(forKey: b), let since = entry else { return out }
        if b == .topMiddle { single = now + Self.double }
        else if !b.isLeftSide || now - since < Self.hold { out.append(b.pressed) }
        return out
    }

    mutating func turn(_ by: Int, _ now: TimeInterval) -> [Action] {
        var out = tick(now)
        let zooming = down.keys.filter(\.isLeftSide)
        for b in zooming { down.updateValue(nil, forKey: b) }
        out.append(zooming.isEmpty ? .turn(by) : .zoom(by))
        return out
    }

    mutating func pressKnob(_ now: TimeInterval) -> [Action] { tick(now) + [.press] }

    /// What only time decides: a button held long enough, or no second press.
    mutating func tick(_ now: TimeInterval) -> [Action] {
        var out: [Action] = []
        if let s = single, now >= s { single = nil; out.append(.queue) }
        for (b, entry) in down {
            if let since = entry, let action = b.held, now - since >= Self.hold {
                down.updateValue(nil, forKey: b)
                out.append(action)
            }
        }
        return out
    }

    /// When `tick` has something to do, or nil.
    var due: TimeInterval? {
        var ends = down.compactMap { b, since in b.held == nil ? nil : since.map { $0 + Self.hold } }
        if let single { ends.append(single) }
        return ends.min()
    }
}
