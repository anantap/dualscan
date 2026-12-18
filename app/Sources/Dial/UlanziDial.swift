import AppKit
import IOKit
import IOKit.hid
import IOKit.hidsystem
import Observation

/// The Ulanzi Dial D100H, paired with this Mac over Bluetooth.
///
/// Out of the box it's a keyboard that turns the volume and presses Play, ⌘C, ⌘V and ⌘Z. While
/// Dual Scan is in front, macOS gives it other keys (the per-device key mapping behind Apple's
/// `hidutil`, TN2450), so the volume stays put and its keys can't be mistaken for your keyboard's.
/// That needs no permission. Switching to another app puts its own keys back.
@Observable
@MainActor
final class UlanziDial {
    nonisolated static let vendor = 0xfff1, product = 0x0082

    private(set) var connected = false
    @ObservationIgnored var onAction: ((Action) -> Void)?
    @ObservationIgnored var onConnection: ((Bool) -> Void)?

    @ObservationIgnored private var gestures = DialGestures()
    @ObservationIgnored private var downKeys: [UInt16: DialButton] = [:]
    @ObservationIgnored private var looking: Timer?
    @ObservationIgnored private var waiting: Timer?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    // MARK: Its keys

    /// Function keys no app or macOS uses by itself; F14 and F15 are left out, they change the
    /// brightness. Control instead of Command marks the side buttons as the Dial's.
    private nonisolated static let keyMap: [(from: Int, to: Int)] = [
        (0xC000000B6, 0x700000068),     // previous track → F13
        (0xC000000CD, 0x70000006B),     // play/pause → F16
        (0xC000000B5, 0x70000006C),     // next track → F17
        (0xC000000E9, 0x70000006D),     // volume up → F18
        (0xC000000EA, 0x70000006E),     // volume down → F19
        (0xC000000E2, 0x70000006F),     // mute → F20
        (0x7000000E3, 0x7000000E4),     // left Command → right Control
    ]

    enum Input: Equatable { case button(DialButton), turn(Int), knob }

    /// What one of the Dial's keys is, or nil for the keyboard's.
    nonisolated static func input(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Input? {
        switch keyCode {
        case 105: return .button(.topLeft)
        case 106: return .button(.topMiddle)
        case 64: return .button(.topRight)
        case 79: return .turn(1)
        case 80: return .turn(-1)
        case 90: return .knob
        default: break
        }
        guard flags.contains(.control), !flags.contains(.command), !flags.contains(.option) else { return nil }
        switch keyCode {
        case 9: return .button(.leftUpper)                                          // V
        case 8: return .button(.leftLower)                                          // C
        case 6: return .button(flags.contains(.shift) ? .rightUpper : .rightLower)  // Z
        default: return nil
        }
    }

    // MARK: Start and stop

    func start() {
        guard looking == nil else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            },
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.letGo() }
            },
            center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.letGo() }
            },
        ]
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] e in
            guard let self, MainActor.assumeIsolated({ self.handle(e) }) else { return e }
            return nil
        }
        looking = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        look()
    }

    /// Is it there, and does it have our keys? It loses them when it sleeps and comes back.
    private func look() {
        let there = Self.services { services in
            for s in services { Self.setKeys(NSApp.isActive ? Self.keyMap : [], on: s) }
            return !services.isEmpty
        }
        if there != connected {
            connected = there
            if !there { reset() }
            onConnection?(there)
        }
    }

    private func letGo() {
        Self.services { for s in $0 { Self.setKeys([], on: s) } }
        reset()
    }

    private func reset() {
        gestures = DialGestures()
        downKeys = [:]
        waiting?.invalidate()
        waiting = nil
    }

    @discardableResult
    private nonisolated static func services<T>(_ use: ([IOHIDServiceClient]) -> T) -> T {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        let all = (IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient]) ?? []
        return withExtendedLifetime(client) {
            use(all.filter {
                IOHIDServiceClientCopyProperty($0, kIOHIDVendorIDKey as CFString) as? Int == vendor
                    && IOHIDServiceClientCopyProperty($0, kIOHIDProductIDKey as CFString) as? Int == product
            })
        }
    }

    private nonisolated static func setKeys(_ map: [(from: Int, to: Int)], on s: IOHIDServiceClient) {
        let key = "UserKeyMapping" as CFString
        let now = IOHIDServiceClientCopyProperty(s, key) as? [[String: Any]] ?? []
        guard now.count != map.count else { return }
        let list = map.map { ["HIDKeyboardModifierMappingSrc": $0.from, "HIDKeyboardModifierMappingDst": $0.to] }
        IOHIDServiceClientSetProperty(s, key, list as CFArray)
    }

    // MARK: Events

    /// True when it was the Dial's, so nothing else gets it.
    func handle(_ e: NSEvent) -> Bool {
        let now = e.timestamp
        if e.type == .keyUp {
            // Its modifiers come up first, so a button is remembered from when it went down.
            if let b = downKeys.removeValue(forKey: e.keyCode) { send(gestures.release(b, now)); return true }
            return Self.input(keyCode: e.keyCode, flags: e.modifierFlags) != nil
        }
        guard let input = Self.input(keyCode: e.keyCode, flags: e.modifierFlags) else { return false }
        switch input {
        case .turn(let by): send(gestures.turn(by, now))
        case .knob: if !e.isARepeat { send(gestures.pressKnob(now)) }
        case .button(let b):
            guard !e.isARepeat else { return true }
            downKeys[e.keyCode] = b
            send(gestures.press(b, now))
        }
        return true
    }

    private func send(_ actions: [Action]) {
        actions.forEach { onAction?($0) }
        waiting?.invalidate()
        waiting = nil
        guard let due = gestures.due else { return }
        let left = max(0, due - ProcessInfo.processInfo.systemUptime) + 0.005
        waiting = Timer.scheduledTimer(withTimeInterval: left, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.send(self.gestures.tick(ProcessInfo.processInfo.systemUptime))
            }
        }
    }
}
