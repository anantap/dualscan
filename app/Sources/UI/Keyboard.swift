import AppKit
import SwiftUI

/// The keys, the same as Dual Scan server's. They go by their place on a US keyboard, so other
/// languages don't matter. They're not menu shortcuts, because a menu shortcut without ⌘ would
/// also fire while typing a roll name.
enum Keys {
    /// Top row up, the row below down; ⇧ is five steps at once.
    private static let pairs: [(up: UInt16, down: UInt16, key: Correction.Key)] = [
        (12, 0, .cyan), (13, 1, .magenta), (14, 2, .yellow), (15, 3, .density),         // Q/A W/S E/D R/F
        (17, 5, .contrast), (16, 4, .black), (32, 38, .white), (34, 40, .saturation),   // T/G Y/H U/J I/K
    ]
    private static let digits: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6]

    static func action(_ e: NSEvent) -> Action? {
        action(code: e.keyCode, flags: e.modifierFlags, characters: e.characters)
    }

    /// What a key press means, or nil to let it through.
    static func action(code: UInt16, flags: NSEvent.ModifierFlags, characters: String? = nil) -> Action? {
        let mods = flags.intersection([.command, .option, .control, .shift])
        if characters == "?", mods.isSubset(of: .shift) { return .help }
        switch mods {
        case []:
            for p in pairs {
                if code == p.up { return .nudge(p.key, 1) }
                if code == p.down { return .nudge(p.key, -1) }
            }
            if let n = digits[code] { return .frame(n) }
            switch code {
            case 124: return .next
            case 123: return .previous
            case 126: return .setting(-1)
            case 125: return .setting(1)
            case 36, 76: return .next           // Return: accept, on to the next
            case 49: return .queue              // Space
            case 7: return .skip                // X
            case 9: return .takePrevious        // V
            case 35: return .preview            // P
            case 11: return .negative           // B
            case 33: return .rotateLeft         // [
            case 30: return .rotateRight        // ]
            case 51: return .reset              // ⌫
            case 53: return .close              // Esc
            case 24, 69: return .turn(1)        // = and keypad +
            case 27, 78: return .turn(-1)       // − and keypad −
            case 29: return .press              // 0
            case 6: return .zoom(1)             // Z
            case 37: return .dialView           // L
            default: return nil
            }
        case .shift:
            for p in pairs {
                if code == p.up { return .nudge(p.key, 5) }
                if code == p.down { return .nudge(p.key, -5) }
            }
            switch code {
            case 124: return .extendNext
            case 123: return .extendPrevious
            case 24: return .turn(1)
            case 6: return .zoom(-1)
            default: return nil
            }
        case .command:
            switch code {
            case 36, 76: return .scan
            case 8: return .copy
            case 9: return .paste
            case 6: return .undo
            default: return nil
            }
        case [.command, .shift]:
            return code == 6 ? .redo : nil
        default:
            return nil
        }
    }

    static let list: [(String, [(String, String)])] = [
        ("Correct", [("Q A", "Cyan"), ("W S", "Magenta"), ("E D", "Yellow"), ("R F", "Density"), ("T G", "Contrast"),
                     ("Y H", "Blacks"), ("U J", "Whites"), ("I K", "Saturation"), ("⇧", "Five steps at once"),
                     ("↑ ↓", "Pick a setting"), ("+ −", "Change it"), ("0", "Back to 0")]),
        ("Frames", [("← →", "Previous, next"), ("⇧← ⇧→", "Select more"), ("1 to 6", "A frame of the strip"), ("Return", "Next frame"),
                    ("P", "Preview"), ("Space", "Preview, then queue"), ("X", "Skip"), ("⌘Return", "Scan, pause"), ("⇧⌘E", "Eject"),
                    ("⌘E", "Export")]),
        ("Edit", [("V", "Same as previous"), ("⌘C ⌘V", "Copy, paste"), ("⌘Z ⇧⌘Z", "Undo, redo"), ("⌫", "Reset"),
                  ("[ ]", "Turn left, right"), ("B", "Negative"), ("Z ⇧Z", "Zoom in, out"), ("L", "Dial view"), ("Esc", "Stop picking, close")]),
    ]
}

/// Listens for the keys while the main window is in front, nothing is being typed and no
/// alert or popover is open.
struct KeyboardCommands: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { e in
                    if e.type == .leftMouseDown {
                        // A click next to the name you're typing is done with it.
                        if let window = e.window, let text = window.firstResponder as? NSTextView, window === NSApp.mainWindow,
                           !text.convert(text.visibleRect, to: nil).insetBy(dx: -8, dy: -8).contains(e.locationInWindow) {
                            window.makeFirstResponder(nil)
                        }
                        return e
                    }
                    guard let window = e.window, window === NSApp.mainWindow, window.isKeyWindow, window.attachedSheet == nil,
                          !(window.firstResponder is NSText), let a = Keys.action(e) else { return e }
                    if e.isARepeat, !a.repeats { return nil }
                    return model.perform(a) ? nil : e
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
            }
    }
}
