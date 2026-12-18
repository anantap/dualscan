import Foundation
import AppKit

/// Everything a key or the Dial can do: one table for both, like `ACTIONS` in Dual Scan server.
enum Action: Equatable {
    case nudge(Correction.Key, Int)
    case setting(Int)            // the setting above or below
    case turn(Int)               // the Dial's knob, per click
    case press                   // and the knob pressed
    case zoom(Int)
    case next, previous, extendNext, extendPrevious
    case frame(Int)
    case queue, skip, scan, preview, eject
    case rotateLeft, rotateRight, negative
    case reset, copy, paste, takePrevious, undo, redo
    case export, dialView, help, close

    /// Goes on while the key is held down.
    var repeats: Bool {
        switch self {
        case .nudge, .setting, .turn, .zoom, .next, .previous, .extendNext, .extendPrevious, .undo, .redo: return true
        default: return false
        }
    }
}

extension AppModel {
    /// Does it; false when it doesn't apply right now, so a key goes on to the rest of the window.
    @discardableResult
    func perform(_ a: Action) -> Bool {
        if showHelp {
            guard a == .close || a == .help else { return false }
            showHelp = false
            return true
        }
        if a == .help { showHelp = true; return true }
        guard mode == .working else { return false }
        switch a {
        case .nudge(let key, let by): nudge(key, by)
        case .turn(let by): nudge(setting, by)
        case .press: change(setting) { _ in 0 }
        case .setting(let by):
            let list = shownCorrections.map(\.key)
            let i = list.firstIndex(of: setting) ?? 0
            setting = list[(i + by + list.count) % list.count]
            tab = .edit
        case .zoom(let by):
            guard selected.display != nil else { return false }
            zoom.zoom(to: zoom.scale * pow(1.25, CGFloat(by)))
        case .next: step(1)
        case .previous: step(-1)
        case .extendNext: step(1, extend: true)
        case .extendPrevious: step(-1, extend: true)
        case .frame(let n):
            guard frames.indices.contains(n - 1) else { return false }
            select(n - 1)
        case .queue:
            // The Dial has one button for it: first press previews, the next puts them in the queue.
            if canPreview, !selectedToPreview.isEmpty { previewSelected() }
            else if !selectedToQueue.isEmpty { selectedToQueue.forEach(addToQueue) }
            else if !selectedInQueue.isEmpty { selectedInQueue.forEach(removeFromQueue) }
            else { return false }
        case .skip: return toggleSkip()
        case .scan:
            if queueRunning { pauseQueue(); return true }
            guard !queue.isEmpty, canPreview else { return false }
            startQueue()
        case .preview:
            guard canPreview, !selectedToPreview.isEmpty else { return false }
            previewSelected()
        case .eject:
            guard holderIn, canPreview else { return false }
            eject()
        case .rotateLeft: return rotate(270)
        case .rotateRight: return rotate(90)
        case .negative:
            guard selected.display != nil else { return false }
            showNegative.toggle()
        case .reset: resetEdit()
        case .copy:
            guard selected.display != nil else { return false }
            copyEdit()
            tell("Frame \(selected.name)'s correction is copied.")
        case .paste:
            guard copiedEdit != nil, !editTargets.isEmpty else { return false }
            pasteEdit()
        case .takePrevious:
            let list = allFrames
            guard let i = list.firstIndex(where: { $0 === selected }), i > 0 else { return false }
            for f in editTargets { apply(list[i - 1].edit, to: f) }
        case .undo:
            guard let e = selected.history.stepBack(from: selected.edit) else { return false }
            selected.edit = e
            render(selected)
        case .redo:
            guard let e = selected.history.stepForward(from: selected.edit) else { return false }
            selected.edit = e
            render(selected)
        case .export:
            if tab == .export { exportNow() } else { tab = .export }
        case .dialView: dialView.toggle()
        case .close:
            if picking != nil { picking = nil } else if selectMode { selectMode = false } else { return false }
        case .help: break
        }
        return true
    }

    // MARK: Corrections

    var shownCorrections: [Correction] { Correction.all.filter { !dialView || $0.dial } }

    func nudge(_ key: Correction.Key, _ by: Int) { change(key, group: "nudge \(key)") { $0 + by } }

    /// Puts a setting on the selected frames: `to` gets each frame's steps and returns the new ones.
    func change(_ key: Correction.Key, group: String? = nil, _ to: (Int) -> Int) {
        let c = Correction.of(key)
        for f in editTargets {
            let was = c.steps(in: f.edit), v = min(c.steps.upperBound, max(c.steps.lowerBound, to(was)))
            guard v != was else { continue }
            var e = f.edit
            e[keyPath: c.path] = c.start + Double(v) * c.step
            apply(e, to: f, group: group)
        }
        if !dialView || c.dial { setting = key }
        tab = .edit
    }

    func resetEdit() { for f in editTargets { apply(EditSettings(), to: f) } }

    private func rotate(_ degrees: Int) -> Bool {
        guard !editTargets.isEmpty else { return false }
        rotateSelected(by: degrees)
        return true
    }

    // MARK: Frames

    private func step(_ by: Int, extend: Bool = false) {
        let list = frames
        guard let i = list.firstIndex(where: { $0 === selected }), list.indices.contains(i + by) else { return }
        select(list[i + by], modifiers: extend ? .shift : [])
    }

    /// Selected frames that can be skipped, or not skipped again.
    var skippable: [Frame] { selectedFrames.filter { !$0.isScanned && $0.phase != .scanning } }
    var skipUndoes: Bool { !skippable.isEmpty && skippable.allSatisfy(\.skipped) }

    func toggleSkip() -> Bool {
        guard !skippable.isEmpty else { return false }
        let on = !skipUndoes
        for f in skippable { f.skipped = on; if on { removeFromQueue(f) } }
        return true
    }

    // MARK: Words

    /// Shows a line over the photo for a few seconds.
    func tell(_ text: String) {
        notice = text
        noticeCount += 1
        let n = noticeCount
        Task { try? await Task.sleep(for: .seconds(5)); if noticeCount == n { notice = nil } }
    }

    /// What the scanner is doing, for the top bar.
    var statusText: String {
        switch connection {
        case .failed: return "Problem"
        case .ready: break
        default: return "Connecting"
        }
        if previewRunning { return "Reading" }
        if queueRunning { return "Scanning" }
        return holderIn ? "Ready" : "Insert a strip"
    }
}
