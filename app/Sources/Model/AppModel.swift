import Foundation
import AppKit
import SwiftUI
import Observation

@Observable
@MainActor
final class AppModel {
    enum Connection: Equatable {
        case searching            // waiting for the scanner on USB
        case opening              // driver opens it: lamp + calibration
        case warmingUp(until: Date)
        case ready
        case failed(String)
    }

    enum Scope: Hashable { case roll, frame }

    // Scanner
    var connection: Connection = .searching
    var useSimulator = false
    private(set) var scanner: ScannerDevice?
    var holderIn = false
    var connectedAt: Date?
    var warmupStarted: Date?

    // Roll
    private(set) var rollName = "Roll 01"
    /// Where scans are kept while you work: ~/Pictures/Dual Scan/<date> <roll>.
    var libraryRoot = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/Dual Scan", isDirectory: true)
    let day = Date().formatted(.iso8601.year().month().day())
    var rollFolder: URL { libraryRoot.appendingPathComponent("\(day) \(rollName)", isDirectory: true) }
    /// Where exports go; chosen in the export sheet, the roll folder by default.
    private var chosenExportFolder: URL?
    var folder: URL {
        get { chosenExportFolder ?? rollFolder }
        set { chosenExportFolder = newValue }
    }
    /// The next file name, like VueScan's `2026-11-29-0001+`; kept between launches.
    var namePattern: NamePattern {
        didSet { if persistNames { UserDefaults.standard.set(namePattern.text, forKey: "namePattern") } }
    }
    /// Off in the self-test, so it never touches the real counter.
    @ObservationIgnored var persistNames = true
    /// Measured once for the roll, on the first preview with something on it; every later
    /// preview and scan uses it, so all frames and the film base compare. Kept across strips.
    var rollExposure: RGBExposure?
    var film: FilmType = .color { didSet { (scanner as? SimulatedScanner)?.film = film; rerenderAll() } }
    var extraWarmupMinutes: Int {
        // The simulator skips it; that's not your choice for the real scanner.
        didSet { if !useSimulator { UserDefaults.standard.set(extraWarmupMinutes, forKey: "extraWarmup") } }
    }
    /// The strip in the holder.
    private(set) var frames: [Frame] = AppModel.strip(1)
    /// Which strip of the roll is in the holder (1, 2, …).
    private(set) var stripNumber = 1
    /// Scanned frames of the strips before this one; their raw files hold the full scans.
    private(set) var earlierScans: [Frame] = []

    static func strip(_ n: Int) -> [Frame] {
        (1...6).map { Frame(number: (n - 1) * 6 + $0, position: $0) }
    }

    /// After a strip with scans comes out, the next one continues the numbering
    /// (07–12, …), so its files never overwrite the previous strip's.
    private func startNextStrip() {
        for f in frames where f.isScanned || f.phase == .scanning {
            if f.rawURL != nil { f.full = nil }   // the raw file has it; keeps memory down over a roll
            earlierScans.append(f)
        }
        stripNumber += 1
        frames = Self.strip(stripNumber)
        // You stay on the scan you were correcting; a frame that wasn't scanned is gone.
        let left = Set(allFrames.map(\.number))
        selection.formIntersection(left)
        if !left.contains(selectedNumber) { selectedNumber = selection.min() ?? frames[0].number }
        selection.insert(selectedNumber)
    }

    /// The whole roll: the scans of earlier strips, then the strip in the holder.
    var allFrames: [Frame] { earlierScans + frames }
    /// The frame on the stage, by its number on the roll.
    private(set) var selectedNumber = 1
    /// Every selected frame's number, the one on the stage included.
    private(set) var selection: Set<Int> = [1]
    var selected: Frame { allFrames.first { $0.number == selectedNumber } ?? frames[0] }
    /// On: a click on the strip adds or removes a frame, like ⌘-click.
    var selectMode = false

    // The window
    enum Tab: Hashable { case edit, scan, export }
    var tab: Tab = .edit
    /// The setting the keys and the Dial change.
    var setting: Correction.Key = .cyan
    /// The settings without rulers, for correcting with the Dial.
    var dialView = false
    var zoom = PhotoZoom()
    var showHelp = false
    var confirmNewRoll = false
    /// A line over the photo that goes away by itself.
    var notice: String?
    @ObservationIgnored var noticeCount = 0
    let dial = UlanziDial()

    // Scanning
    var rollSettings = ScanSettings()
    var settingsScope: Scope = .roll
    var previewRunning = false
    var queueRunning = false
    var pauseRequested = false
    var activeFrame: Frame?

    // Editing
    /// Density of the film base per channel, used for the whole roll.
    var filmBase: [Double]?
    var baseSource: BaseSource = .measured
    enum BaseSource: Equatable { case measured, picked, stock(String) }
    var baseFromPicker: Bool { baseSource != .measured }
    /// What a click on the image does.
    enum Picking { case base, neutral }
    var picking: Picking?
    /// Film bases saved per film stock, e.g. "Portra 400".
    var savedStocks: [String: [Double]] = (UserDefaults.standard.dictionary(forKey: "filmStocks") as? [String: [Double]]) ?? [:] {
        didSet { UserDefaults.standard.set(savedStocks, forKey: "filmStocks") }
    }
    /// The stage shows what the scanner saw instead of the photo.
    var showNegative = false
    /// What the Export tab writes, and whether for the whole roll or the selection.
    var exportOptions = ExportOptions.last
    var exportWholeRoll = false
    var lastOpenApp = UserDefaults.standard.string(forKey: "openApp") {
        didSet { UserDefaults.standard.set(lastOpenApp, forKey: "openApp") }
    }
    /// Frames done and total while an export runs.
    var exportProgress: (done: Int, total: Int)?
    var message: String?

    init() {
        let saved = UserDefaults.standard.object(forKey: "extraWarmup") as? Int
        extraWarmupMinutes = saved ?? 2
        let today = Date().formatted(.iso8601.year().month().day())
        let stored = UserDefaults.standard.string(forKey: "namePattern").flatMap(NamePattern.init)
        namePattern = (stored ?? .defaultPattern(day: today)).withDate(today)
    }

    // MARK: - Derived

    var queue: [Frame] { frames.filter { $0.phase == .queued } }
    var scannedCount: Int { frames.filter(\.isScanned).count }
    var previewedCount: Int { frames.filter { $0.phase != .empty && $0.phase != .previewing }.count }
    var hasPreviews: Bool { frames.contains { $0.preview != nil } }

    func settings(for f: Frame) -> ScanSettings { f.ownSettings ?? rollSettings }
    func edit(for f: Frame) -> EditSettings { f.edit }

    /// Binding target for the scan settings card.
    var shownSettings: ScanSettings {
        get { settingsScope == .frame ? (selected.ownSettings ?? rollSettings) : rollSettings }
        set {
            if settingsScope == .frame {
                for f in selectedFrames where !f.isScanned { f.ownSettings = newValue }
            } else { rollSettings = newValue }
        }
    }

    /// Binding target for the edit cards. With several frames selected, a
    /// change goes to all of them: the setting that moved gets the new value
    /// everywhere, the other settings stay as each frame had them.
    var shownEdit: EditSettings {
        get { selected.edit }
        set { setEdit(newValue, syncSelection: true) }
    }

    func setEdit(_ e: EditSettings, syncSelection: Bool) {
        let old = selected.edit
        apply(e, to: selected)
        guard syncSelection else { return }
        for f in editTargets where f !== selected {
            apply(f.edit.applying(changesFrom: old, to: e), to: f)
        }
    }

    /// Every change of a base edit goes through here, so it can be undone. Changes in the
    /// same `group` that follow each other quickly (one drag, a turn of the knob) undo at once.
    func apply(_ e: EditSettings, to f: Frame, group: String? = nil) {
        guard e != f.edit else { return }
        f.history.record(f.edit, group: group)
        f.edit = e
        render(f)
    }

    /// Selected frames that have an image to edit.
    var editTargets: [Frame] { selectedFrames.filter { $0.display != nil } }

    /// "Frame 03" or "3 frames".
    var editTargetLabel: String {
        let n = max(1, editTargets.count)
        return n == 1 ? "Frame \(selected.name)" : "\(n) frames"
    }

    /// The base edit copied with ⇧⌘C.
    var copiedEdit: EditSettings?

    func copyEdit() { copiedEdit = selected.edit }

    /// Pastes the copied base edit on every selected frame.
    func pasteEdit() {
        guard let e = copiedEdit else { return }
        for f in editTargets { apply(e, to: f) }
    }

    /// Gives every other frame of the roll the selected frame's base edit.
    func copyEditToAll() {
        for f in allFrames where f !== selected && f.editSource != nil { apply(selected.edit, to: f) }
    }

    // MARK: - Connecting

    func start() {
        SaneSession.configure()
        if CommandLine.arguments.contains("--simulate") || CommandLine.arguments.contains("--selftest") {
            useSimulator = true
            extraWarmupMinutes = 0
        }
        Task { await connect() }
    }

    func useSimulatedScanner() {
        useSimulator = true
        if case .searching = connection { } else { return }
    }

    private func connect() async {
        connection = .searching
        var device: ScannerDevice?
        while device == nil {
            if useSimulator {
                device = SimulatedScanner(film: film)
                break
            }
            let found: (name: String, model: String)? = await withCheckedContinuation { c in
                SaneSession.queue.async { c.resume(returning: SaneSession.findDualIV()) }
            }
            if let found {
                device = SaneScanner(deviceName: found.name, displayName: found.model)
            } else {
                try? await Task.sleep(for: .seconds(2))
            }
        }
        guard let device else { return }
        scanner = device
        connection = .opening
        warmupStarted = Date()
        do {
            try await device.open()
        } catch {
            connection = .failed(error.localizedDescription)
            return
        }
        connectedAt = Date()
        let until = Date().addingTimeInterval(Double(extraWarmupMinutes) * 60)
        connection = .warmingUp(until: until)
        while Date() < until, case .warmingUp = connection {
            try? await Task.sleep(for: .milliseconds(250))
        }
        connection = .ready
        await waitForHolder()
    }

    func skipWarmup() {
        if case .warmingUp = connection { connection = .ready }
    }

    func retryConnection() {
        Task { await connect() }
    }

    private func waitForHolder() async {
        guard let scanner else { return }
        while !(await scanner.holderPresent()) {
            try? await Task.sleep(for: .seconds(1.5))
        }
        holderIn = true
        // Nothing is scanned yet: every frame is selected, so a full strip is one press of Preview.
        // Still correcting an earlier strip: you stay there, and Preview means the new strip.
        guard !earlierScans.contains(where: { $0 === selected }) else { return }
        selection = Set(frames.map(\.number))
        selectedNumber = frames[0].number
    }

    func eject() {
        guard let scanner, !queueRunning, !previewRunning, !ejecting else { return }
        ejecting = true
        Task {
            do { try await scanner.eject() } catch { message = error.localizedDescription }
            holderIn = false
            ejecting = false
            if frames.contains(where: \.isScanned) {
                startNextStrip()
            } else {
                for f in frames { f.reset() }   // nothing scanned: the same strip can go back in
            }
            await waitForHolder()
        }
    }

    // MARK: - Preview

    /// Selected frames that have no preview yet.
    var selectedToPreview: [Frame] { selectedFrames.filter { $0.phase == .empty } }

    /// Frames in the preview that runs now, for the "2/4" count.
    private(set) var previewTotal = 0
    private(set) var previewDone = 0

    /// The holder is in and the scanner is free.
    var canPreview: Bool { holderIn && !ejecting && !previewRunning && !queueRunning }
    private(set) var ejecting = false

    /// What Preview does: the selected frames without one, or a strip that just went in.
    var framesToPreview: [Frame] {
        if !selectedToPreview.isEmpty { return selectedToPreview }
        return earlierScans.contains { $0 === selected } && frames.allSatisfy { $0.phase == .empty } ? frames : []
    }

    func previewSelected() {
        let list = framesToPreview
        guard canPreview, !list.isEmpty else { return }
        Task { await previewFrames(list) }
    }

    func previewFrames(_ list: [Frame]) async {
        guard scanner != nil, !previewRunning else { return }
        previewRunning = true
        previewTotal = list.count
        previewDone = 0
        defer { previewRunning = false; activeFrame = nil }
        guard await previewPass(list) else { return }
        // Frames previewed before the roll exposure was known (a blank first frame)
        // are previewed again at it, so every frame and the film base compare.
        if rollExposure != nil {
            let again = frames.filter { ($0.phase == .previewed || $0.phase == .queued) && !$0.atRollExposure }
            if !again.isEmpty {
                previewTotal += again.count
                guard await previewPass(again) else { return }
            }
        }
        estimateFilmBase()
    }

    /// Previews frames that aren't scanned; false when stopped or failed.
    private func previewPass(_ list: [Frame]) async -> Bool {
        guard let scanner else { return false }
        for f in list where f.phase == .empty || f.phase == .previewed || f.phase == .queued {
            let before = f.phase
            let settings = requestSettings(for: f, preview: true)
            f.phase = .previewing
            f.progress = 0
            activeFrame = f
            do {
                let result = try await scanner.scan(ScanRequest(frame: f.position, settings: settings, preview: true)) { p in
                    Task { @MainActor in f.progress = p }
                }
                f.preview = result.image
                f.lastExposure = result.exposure
                f.phase = before == .queued ? .queued : .previewed
                previewDone += 1
                await prepare(f, from: result.image)
                let blank = f.histogram.map(isBlank) ?? false
                if blank { f.skipped = true }
                if !settings.autoExposure {
                    f.atRollExposure = true
                } else if !blank, rollExposure == nil, let e = result.exposure {
                    // The first frame with something on it sets the exposure for the roll;
                    // frames previewed at an earlier one get previewed again.
                    rollExposure = e
                    for other in frames { other.atRollExposure = false }
                    f.atRollExposure = true
                } else {
                    f.atRollExposure = false
                }
            } catch ScannerError.cancelled {
                f.phase = before
                return false
            } catch {
                f.phase = before
                f.error = error.localizedDescription
                message = error.localizedDescription
                return false
            }
        }
        return true
    }

    /// Measures the roll exposure again on the selected frame (or the next one
    /// with something on it) and previews the strip's other frames at it.
    func measureExposureAgain() {
        guard !previewRunning, !queueRunning else { return }
        let previewable: (Frame) -> Bool = { $0.phase == .empty || $0.phase == .previewed || $0.phase == .queued }
        let first = previewable(selected) ? [selected] : []
        let others = frames.filter { $0 !== selected && ($0.phase == .previewed || $0.phase == .queued) }
        guard canPreview, !(first + others).isEmpty else { return }
        let old = rollExposure
        rollExposure = nil
        Task {
            await previewFrames(first + others)
            // Stopped (or failed) before a frame with something on it: keep what the roll had.
            if rollExposure == nil { rollExposure = old }
        }
    }

    /// What the scanner gets for a frame: with auto exposure, the roll's exposure
    /// once it is measured (the first preview measures it).
    func requestSettings(for f: Frame, preview: Bool) -> ScanSettings {
        var s = preview ? rollSettings : settings(for: f)
        if s.autoExposure, let e = rollExposure {
            s.autoExposure = false
            s.exposure = e
        }
        return s
    }

    /// Unexposed film: almost no spread in density.
    private func isBlank(_ h: Converter.Histogram) -> Bool {
        guard h.total > 0 else { return true }
        let lo = Converter.percentile(h.counts[1], total: h.total, 0.02)
        let hi = Converter.percentile(h.counts[1], total: h.total, 0.98)
        return hi - lo < 0.08
    }

    func stopPreview() { scanner?.cancel() }

    // MARK: - Queue

    func addToQueue(_ f: Frame) {
        guard f.phase == .previewed, !f.skipped else { return }
        f.phase = .queued
    }

    func addAllToQueue() {
        for f in frames where f.phase == .previewed && !f.skipped { f.phase = .queued }
    }

    func removeFromQueue(_ f: Frame) {
        if f.phase == .queued { f.phase = .previewed }
    }

    func clearQueue() {
        for f in frames where f.phase == .queued { f.phase = .previewed }
    }

    func startQueue() {
        guard !queueRunning, !previewRunning else { return }
        Task {
            // When the queue has scanned everything on the strip, the strip comes out by itself.
            if await runQueue(), autoEject, !stripHasMoreToScan { eject() }
        }
    }

    /// Eject the strip after the queue finishes it (the self-test turns this off for a while).
    @ObservationIgnored var autoEject = true

    /// A frame on the strip that isn't scanned and isn't skipped (ring): ejecting now would
    /// mean putting the strip back in for it.
    var stripHasMoreToScan: Bool {
        frames.contains { !$0.skipped && !$0.isScanned && $0.phase != .scanning }
    }

    func pauseQueue() { pauseRequested = true }

    /// When the scanner last delivered a frame, to measure how long it waits.
    @ObservationIgnored private var lastScanEnded: Date?

    /// Scans the queue; true when it ran out (not paused, no error), with every scan saved.
    private func runQueue() async -> Bool {
        guard let scanner else { return false }
        queueRunning = true
        pauseRequested = false
        defer { queueRunning = false; activeFrame = nil; pauseRequested = false }
        // Frames added while the queue runs are picked up too.
        while !pauseRequested, let f = frames.first(where: { $0.phase == .queued }) {
            f.phase = .scanning
            f.progress = 0
            activeFrame = f
            assignName(f)
            if let t = lastScanEnded { SelfTest.log(String(format: "scanner idle between frames: %.0f ms", Date().timeIntervalSince(t) * 1000)) }
            do {
                let result = try await scanner.scan(ScanRequest(frame: f.position, settings: requestSettings(for: f, preview: false), preview: false)) { p in
                    Task { @MainActor in f.progress = p }
                }
                lastScanEnded = Date()
                f.full = result.image
                f.lastExposure = result.exposure
                f.lastFocus = result.focus
                // Saving and the editing copy happen next to the next scan,
                // so the scanner never waits for them.
                Task { await finishScan(f, result.image) }
            } catch ScannerError.cancelled {
                f.phase = .queued
                return false
            } catch {
                f.phase = .queued
                f.error = error.localizedDescription
                message = error.localizedDescription
                return false
            }
        }
        if pauseRequested { return false }
        // The last frames are still being saved; they go with the strip only once they're done.
        while frames.contains(where: { $0.phase == .scanning }) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }

    private func finishScan(_ f: Frame, _ image: Image16) async {
        f.fullSize = (image.width, image.height)
        await saveRaw(f, image)
        f.proxy = await Task.detached(priority: .userInitiated) { image.downscaled(maxEdge: AppModel.editEdge) }.value
        await prepare(f, from: f.proxy!)
        f.phase = .scanned
    }

    private func saveRaw(_ f: Frame, _ img: Image16) async {
        await beginSave()
        defer { endSave() }
        let url = rollFolder.appendingPathComponent("Raw/\(fileStem(f))_raw.tif")
        do {
            try await Task.detached {
                try ImageFiles.writeTIFF16(img.data, width: img.width, height: img.height, to: url, linear: true)
            }.value
            f.rawURL = url
        } catch {
            message = error.localizedDescription
        }
    }

    @ObservationIgnored private var renaming = false
    @ObservationIgnored private var savesInFlight = 0

    /// A file is about to be written into the roll folder. While the folder is being
    /// renamed this waits, so the file lands in the new folder; a rename waits for it.
    func beginSave() async {
        while renaming { try? await Task.sleep(for: .milliseconds(50)) }
        savesInFlight += 1
    }

    func endSave() { savesInFlight -= 1 }

    /// Renames the roll; once its folder exists, the folder is renamed on disk too and
    /// the scans' raw files follow. False when the name can't be used (the folder exists).
    @discardableResult
    func renameRoll(to newName: String) async -> Bool {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":") else { return false }
        guard name != rollName else { return true }
        guard !renaming else { return false }
        let fm = FileManager.default
        renaming = true
        defer { renaming = false }
        // A save that is under way may be about to create the roll folder: let it finish first.
        while savesInFlight > 0 { try? await Task.sleep(for: .milliseconds(50)) }
        let old = rollFolder
        let new = libraryRoot.appendingPathComponent("\(day) \(name)", isDirectory: true)
        guard fm.fileExists(atPath: old.path) else {
            rollName = name
            return true
        }
        if fm.fileExists(atPath: new.path) {
            message = "There's already a folder called “\(new.lastPathComponent)”."
            return false
        }
        do {
            try fm.moveItem(at: old, to: new)
        } catch {
            message = error.localizedDescription
            return false
        }
        rollName = name
        for f in earlierScans + frames {
            if let u = f.rawURL, u.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == old.standardizedFileURL {
                f.rawURL = new.appendingPathComponent("Raw").appendingPathComponent(u.lastPathComponent)
            }
        }
        if chosenExportFolder?.standardizedFileURL == old.standardizedFileURL { chosenExportFolder = new }
        return true
    }

    // MARK: - New roll

    /// Nothing is being scanned, saved or exported, so the roll can go.
    var canStartNewRoll: Bool {
        !previewRunning && !queueRunning && !ejecting && exportProgress == nil && !frames.contains { $0.phase == .scanning }
    }

    /// Starts an empty roll. The raw scans and exports of this one stay in its folder.
    func newRoll() {
        guard canStartNewRoll else { return }
        var name = Self.nextRollName(rollName)
        while FileManager.default.fileExists(atPath: libraryRoot.appendingPathComponent("\(day) \(name)").path) { name = Self.nextRollName(name) }
        rollName = name
        earlierScans = []
        stripNumber = 1
        frames = Self.strip(1)
        selection = holderIn ? Set(1...6) : [1]
        selectedNumber = 1
        rollExposure = nil
        rollSettings.autoExposure = true
        settingsScope = .roll
        showNegative = false
        picking = nil
        zoom = PhotoZoom()
        tab = .edit
        // A saved film stock stays chosen: the next roll is often the same film.
        if case .stock = baseSource {} else { baseSource = .measured; filmBase = nil }
    }

    /// "Roll 01" → "Roll 02"; a name without a number gets one.
    static func nextRollName(_ name: String) -> String {
        let digits = String(name.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        guard let n = Int(digits), n < Int.max else { return name + " 2" }
        return name.dropLast(digits.count) + String(format: "%0\(digits.count)d", n + 1)
    }

    // MARK: - Conversion

    /// Histogram, negative images and first positive for a fresh scan or preview.
    private func prepare(_ f: Frame, from img: Image16) async {
        // Measured once per source, off the main thread.
        (f.histogram, f.baseEstimate) = await Task.detached { (Converter.histogram(img), Converter.estimateBase(img)) }.value
        estimateFilmBase()
        await updateSources(f)
        rerenderAll()
    }

    /// The thinnest density over all frames: the film base. Blank frames
    /// (unexposed film) count too, and are the best sample there is.
    private func estimateFilmBase() {
        guard baseSource == .measured else { return }
        let bases = allFrames.compactMap(\.baseEstimate)
        guard !bases.isEmpty else { return }
        filmBase = (0..<3).map { c in bases.map { $0[c] }.min()! }
    }

    /// Handles a click on the image while picking; `point` is 0...1 in the shown image.
    func pick(atUnit point: CGPoint) {
        guard let mode = picking, let rotated = selected.display else { return }
        let x = min(rotated.width - 1, Int(point.x * Double(rotated.width)))
        let y = min(rotated.height - 1, Int(point.y * Double(rotated.height)))
        let r = max(2, min(rotated.width, rotated.height) / 200)
        let D = Converter.sampleDensity(rotated, x: x, y: y, radius: r)
        picking = nil
        switch mode {
        case .base:
            filmBase = D
            baseSource = .picked
            rerenderAll()
        case .neutral:
            // Balance this frame so the clicked spot comes out grey.
            let n = Converter.normalized(analysis(for: selected), D, positive: film == .slide)
            let m = (n[0] + n[1] + n[2]) / 3
            var e = selected.edit
            e.wb = n.map { m - $0 }
            e.temp = 0
            e.tint = 0
            // The grey spot belongs to this photo, so only this frame changes.
            setEdit(e, syncSelection: false)
        }
    }

    func resetBase() {
        baseSource = .measured
        filmBase = nil
        estimateFilmBase()
        rerenderAll()
    }

    func useStock(_ name: String) {
        guard let b = savedStocks[name] else { return }
        filmBase = b
        baseSource = .stock(name)
        rerenderAll()
    }

    func saveStock(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let b = filmBase else { return }
        savedStocks[name] = b
        baseSource = .stock(name)
    }

    func deleteStock(_ name: String) {
        savedStocks[name] = nil
        if baseSource == .stock(name) { resetBase() }
    }

    /// The conversion is shared by the whole roll.
    func analysis(for f: Frame) -> Converter.Analysis { rollAnalysis() }

    func rollAnalysis() -> Converter.Analysis {
        let hist: Converter.Histogram?
        do {
            let scanned = allFrames.filter { $0.isScanned }.compactMap(\.histogram)
            let pool = scanned.isEmpty ? frames.filter { !$0.skipped }.compactMap(\.histogram) : scanned
            hist = pool.isEmpty ? nil : Converter.Histogram.merged(pool)
        }
        return Converter.analyze(hist, base: filmBase)
    }

    /// Long edge of the editing copy of a scan: sharp on the stage of a Retina screen.
    nonisolated static let editEdge = 2400
    /// Long edge of the strip thumbnails.
    nonisolated static let thumbEdge = 480

    /// Makes the turned stage and strip copies of a frame and its negative
    /// images. Runs when the source or the rotation changes, not per render.
    func updateSources(_ f: Frame) async {
        guard let src = f.editSource else { return }
        let rotation = f.rotation
        let (display, thumb, negative, negativeThumb) = await Task.detached(priority: .userInitiated) {
            let d = src.rotated(rotation)
            let t = d.downscaled(maxEdge: AppModel.thumbEdge)
            return (d, t, d.negativeCGImage(), t.negativeCGImage())
        }.value
        // A newer source or rotation may have arrived meanwhile.
        guard f.editSource?.width == src.width, f.rotation == rotation else { return }
        f.display = display
        f.thumb = thumb
        f.negativeImage = negative
        f.negativeThumb = negativeThumb
        f.positiveStale = true
        render(f)
    }

    /// Redraws every frame after a roll-wide change. Only the selected frame
    /// renders at stage size; the rest only redraw their thumbnail.
    func rerenderAll() {
        let an = rollAnalysis()
        for f in allFrames where f.display != nil { render(f, analysis: an) }
    }

    private var rendering: Set<Int> = []
    private var renderAgain: Set<Int> = []
    private var renderCounter = 0

    /// At most one render per frame runs at a time. Changes that arrive while
    /// one runs are drawn right after it, with the newest settings, so a fast
    /// slider never piles up work and the image keeps following it.
    func render(_ f: Frame, analysis given: Converter.Analysis? = nil) {
        guard f.display != nil else { return }
        renderCounter += 1
        f.requestedRender = renderCounter
        if rendering.contains(f.number) { renderAgain.insert(f.number); return }
        rendering.insert(f.number)

        let ticket = renderCounter
        let params = Converter.params(given ?? rollAnalysis(), f.edit, film: film)
        let display = f === selected ? f.display : nil
        let thumb = f.thumb
        Task {
            let (big, small) = await Task.detached(priority: .userInitiated) { () -> (CGImage?, CGImage?) in
                func draw(_ img: Image16?) -> CGImage? {
                    img.flatMap { CGImage.rgba8(Converter.render8($0, params), width: $0.width, height: $0.height) }
                }
                return (draw(display), draw(thumb))
            }.value
            if let big { f.positiveImage = big; f.positiveStale = false } else { f.positiveStale = true }
            if let small { f.positiveThumb = small }
            f.shownRender = ticket
            rendering.remove(f.number)
            if renderAgain.remove(f.number) != nil || (f === selected && f.positiveStale) { render(f) }
        }
    }

    func rotateSelected(by degrees: Int = 270) {
        for f in editTargets {
            f.rotation = (f.rotation + degrees) % 360
            Task { await updateSources(f) }
        }
        zoom = PhotoZoom()
    }

    func setSettingsScope(_ s: Scope) {
        settingsScope = s
        for f in selectedFrames where !f.isScanned {
            if s == .frame, f.ownSettings == nil { f.ownSettings = selected.ownSettings ?? rollSettings }
            if s == .roll { f.ownSettings = nil }
        }
    }

    /// Selects a frame of the strip in the holder, 0...5.
    func select(_ i: Int, modifiers: EventModifiers = []) { select(frames[i], modifiers: modifiers) }

    /// Click selects one frame; ⌘-click adds or removes; ⇧-click selects a range.
    func select(_ f: Frame, modifiers: EventModifiers = []) {
        let was = selectedNumber
        if modifiers.contains(.command) {
            if selection.contains(f.number), selection.count > 1 {
                selection.remove(f.number)
                if selectedNumber == f.number { selectedNumber = selection.min()! }
            } else {
                selection.insert(f.number)
                selectedNumber = f.number
            }
        } else if modifiers.contains(.shift) {
            let r = min(f.number, selectedNumber)...max(f.number, selectedNumber)
            selection.formUnion(allFrames.map(\.number).filter(r.contains))
            selectedNumber = f.number
        } else {
            selection = [f.number]
            selectedNumber = f.number
        }
        settingsScope = selected.ownSettings == nil ? .roll : .frame
        if selectedNumber != was { showNegative = false; zoom = PhotoZoom() }
        if selected.positiveStale { render(selected) }
    }

    /// All frames in the current selection, in roll order.
    var selectedFrames: [Frame] { allFrames.filter { selection.contains($0.number) } }
    /// Selected frames that can go into the queue.
    var selectedToQueue: [Frame] { selectedFrames.filter { $0.phase == .previewed && !$0.skipped } }
    var selectedInQueue: [Frame] { selectedFrames.filter { $0.phase == .queued } }

    /// Scanned frames in the current selection, in roll order.
    var selectedScans: [Frame] { selectedFrames.filter(\.isScanned) }

    // MARK: - Export

    func fileStem(_ f: Frame) -> String { f.fileName ?? f.name }

    /// Gives a frame the next name when its scan starts, so names follow the scan
    /// order. A name already in the roll's Raw folder or on another frame is skipped.
    func assignName(_ f: Frame) {
        guard f.fileName == nil else { return }
        let raw = rollFolder.appendingPathComponent("Raw")
        var taken = Set(((try? FileManager.default.contentsOfDirectory(atPath: raw.path)) ?? [])
            .filter { $0.hasSuffix("_raw.tif") }.map { String($0.dropLast("_raw.tif".count)) })
        // Names already in the export folder too, so an export never overwrites an earlier roll.
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            if file.hasSuffix("_raw.tif") { taken.insert(String(file.dropLast("_raw.tif".count))) }
            else if file.hasSuffix(".tif") || file.hasSuffix(".jpg") { taken.insert(String(file.dropLast(4))) }
        }
        taken.formUnion((frames + earlierScans).compactMap(\.fileName))
        namePattern = namePattern.skipping(taken)
        f.fileName = namePattern.next
        namePattern = namePattern.advanced()
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.directoryURL = folder.deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { folder = url }
    }

    func revealFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
}
