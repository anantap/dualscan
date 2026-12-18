import SwiftUI

/// `--selftest <dir>`: runs the whole flow on the simulated scanner, saves a
/// picture of the window at each step and the exported files, then quits.
@MainActor
enum SelfTest {
    static var outputDir: URL? {
        guard let i = CommandLine.arguments.firstIndex(of: "--selftest"), i + 1 < CommandLine.arguments.count else { return nil }
        return URL(fileURLWithPath: CommandLine.arguments[i + 1], isDirectory: true)
    }

    static func run(_ model: AppModel, to dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        runChecks()
        await runModelChecks(dir)
        if CommandLine.arguments.contains("--checks-only") { NSApp.terminate(nil); return }
        model.libraryRoot = dir.appendingPathComponent("Library")
        model.autoEject = false   // strip 1 stays in for the editing checks; strip 2 tests it
        model.folder = dir.appendingPathComponent("Export")
        model.persistNames = false   // the real preferences keep their own counter
        model.namePattern = NamePattern("Test-0001+")!
        func picture(_ name: String, _ view: some View, scale: CGFloat = 1) {
            let r = ImageRenderer(content: view.environment(model))
            r.scale = scale
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("\(name).png"))
            }
        }
        /// The real window, so text fields and scrolling parts are in it too.
        func shot(_ name: String, width: CGFloat = 1440, height: CGFloat = 900) async {
            log("shot \(name): mode=\(model.mode) connection=\(model.connection)")
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.styleMask.contains(.resizable) }),
                  let view = window.contentView?.superview else { return log("shot \(name): no window") }
            window.setContentSize(NSSize(width: width, height: height))
            try? await Task.sleep(for: .milliseconds(400))
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
        }
        func wait(_ cond: () -> Bool, _ limit: Double = 120) async {
            let end = Date().addingTimeInterval(limit)
            while !cond() && Date() < end { try? await Task.sleep(for: .milliseconds(200)) }
        }

        try? await Task.sleep(for: .milliseconds(500))
        await shot("0-connect")
        await wait { model.holderIn }
        try? await Task.sleep(for: .milliseconds(500))
        check("no auto preview", model.previewedCount == 0 && !model.previewRunning && model.selection.count == 6,
              "previewed \(model.previewedCount), running \(model.previewRunning), selected \(model.selection.count)")
        await shot("1-holder-in")
        // A strip of four: preview 01–04 only.
        model.select(0); model.select(3, modifiers: .shift)
        // With a real key press, as in a window that just opened: no text field may have taken the keys.
        let window = NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.resizable) }
        check("no text field has the keys", !(window?.firstResponder is NSText), "\(String(describing: window?.firstResponder))")
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        await wait({ window?.isKeyWindow == true && NSApp.mainWindow === window }, 3)
        if let window, window.isKeyWindow, NSApp.mainWindow === window,
           let p = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                    windowNumber: window.windowNumber, context: nil, characters: "p", charactersIgnoringModifiers: "p",
                                    isARepeat: false, keyCode: 35) {
            NSApp.postEvent(p, atStart: false)
            await wait({ model.previewRunning }, 2)
            check("P previews", model.previewRunning)
        } else { log("P key not tried: the window isn't in front") }
        if !model.previewRunning { model.perform(.preview) }
        await wait { model.previewRunning }
        try? await Task.sleep(for: .seconds(1))
        await shot("2-previewing")
        await wait { !model.previewRunning }
        check("preview 4", model.frames.map { $0.phase == .empty } == [false, false, false, false, true, true],
              model.frames.map { "\($0.name)=\($0.phase)" }.joined(separator: " "))
        model.select(0)
        let started = model.perform(.preview)
        try? await Task.sleep(for: .milliseconds(300))
        check("preview nothing new", !started && !model.previewRunning)
        model.select(4); model.select(5, modifiers: .shift)
        model.perform(DialButton.topMiddle.pressed)
        await wait({ model.previewRunning }, 2)
        check("dial previews", model.previewRunning)
        await wait { !model.previewRunning && model.previewedCount == 6 }
        check("roll exposure", model.rollExposure == RGBExposure(r: 412, g: 980, b: 1240), "\(String(describing: model.rollExposure))")
        check("all at roll exposure", model.frames.allSatisfy(\.atRollExposure), model.frames.map { "\($0.name)=\($0.atRollExposure)" }.joined(separator: " "))
        do {
            // Stopping "Measure again" keeps the exposure the roll had.
            let before = model.rollExposure
            model.select(0)
            model.measureExposureAgain()
            await wait({ model.previewRunning }, 5)
            model.stopPreview()
            await wait { !model.previewRunning }
            check("measure stopped keeps exposure", before != nil && model.rollExposure == before, "\(String(describing: model.rollExposure))")
            // Preview the strip again at it, so the rest of the run starts as before.
            model.measureExposureAgain()
            await wait({ model.previewRunning }, 5)
            await wait { !model.previewRunning }
        }
        do {
            model.select(0)
            let was = model.showNegative
            let handled = model.perform(.negative)
            check("B shows the negative", !was && handled && model.showNegative, "was \(was), handled \(handled), now \(model.showNegative)")
            model.perform(.negative)
            try? await Task.sleep(for: .seconds(1))
            await shot("3-preview-positive")
        }
        model.select(2)
        model.select(4, modifiers: .shift)
        log("shift-select 03…05 → can add: " + model.selectedToQueue.map(\.name).joined(separator: ","))
        await shot("3-shift-selected")
        model.select(2)
        await shot("3-preview-done")
        // Keys: → → ⇧→ selects 03…04, Q queues them, Q again takes them out.
        model.select(0)
        model.perform(.next); model.perform(.next); model.perform(.extendNext)
        let sel = model.selectedFrames.map(\.name).joined(separator: ",")
        model.perform(.queue)
        let queued = model.queue.map(\.name).joined(separator: ",")
        model.perform(.queue)
        model.perform(.previous)
        log("keys: selected \(sel) · Q queued \(queued) · Q again leaves \(model.queue.count) · ← lands on \(model.selected.name)")
        model.select(0)
        model.perform(.queue)
        model.select(1)
        model.perform(.queue)
        await shot("3b-queue")
        model.perform(.scan)
        await wait { model.frames[0].isScanned }
        model.addAllToQueue()
        model.select(0)
        try? await Task.sleep(for: .seconds(1))
        await shot("4-editing-while-scanning")
        await wait { !model.queueRunning && model.queue.isEmpty }
        do {
            let raws = (try? FileManager.default.contentsOfDirectory(atPath: model.rollFolder.appendingPathComponent("Raw").path))?.sorted() ?? []
            check("names strip 1", raws == (1...5).map { String(format: "Test-%04d_raw.tif", $0) }, raws.joined(separator: ","))
            check("names next", model.namePattern.text == "Test-0006+", model.namePattern.text)
        }
        model.select(0)
        await measureSlider(model, roll: false)
        await measureSlider(model, roll: true)
        do {
            let f = model.selected
            func sizes() -> String {
                [f.positiveImage, f.positiveThumb, f.negativeImage, f.negativeThumb]
                    .map { $0.map { "\($0.width)×\($0.height)" } ?? "-" }.joined(separator: " ")
            }
            model.rotateSelected()
            await wait({ f.positiveImage.map { $0.height > $0.width } ?? false }, 5)
            try? await Task.sleep(for: .milliseconds(200))
            log("rotated left: " + sizes())
            for _ in 0..<3 { model.rotateSelected() }
            await wait({ f.positiveImage.map { $0.width > $0.height } ?? false }, 5)
            try? await Task.sleep(for: .milliseconds(200))
            log("rotated back: " + sizes())
        }
        // Sync: frame 02 gets its own contrast, then 01 + 02 move exposure together.
        let (f1, f2, f3) = (model.frames[0], model.frames[1], model.frames[2])
        model.select(1)
        model.shownEdit.contrast = 60
        model.select(0)
        model.select(1, modifiers: .command)
        model.shownEdit.exposure = 25
        log("sync: 01 exposure \(f1.edit.exposure) contrast \(f1.edit.contrast) · 02 exposure \(f2.edit.exposure) contrast \(f2.edit.contrast) · label \(model.editTargetLabel)")
        model.copyEdit()
        model.select(2)
        model.pasteEdit()
        log("paste on 03: \(f3.edit == f2.edit ? "same as 02" : "DIFFERENT")")
        do {
            // Corrections in steps, undo and redo, the Dial and zoom.
            model.select(0)
            let start = f1.edit
            model.nudge(.cyan, 2); model.nudge(.magenta, -1); model.perform(.nudge(.density, 3))
            check("correct in steps", f1.edit.cyan == 2 && f1.edit.magenta == -1 && f1.edit.density == 3 && model.setting == .density, "\(f1.edit)")
            try? await Task.sleep(for: .seconds(1))
            await shot("4c-corrected", width: 1180, height: 820)
            for _ in 0..<3 { model.perform(.undo) }
            check("undo", f1.edit == start, "\(f1.edit)")
            for _ in 0..<3 { model.perform(.redo) }
            check("redo", f1.edit.cyan == 2 && f1.edit.density == 3 && !model.perform(.redo), "\(f1.edit)")
            model.startDial()
            model.dialView = true
            model.setting = .magenta
            for a in [Action.turn(1), .turn(1), .turn(1)] { model.dial.onAction?(a) }
            check("dial turns the setting", f1.edit.magenta == 2, "\(f1.edit.magenta)")
            model.perform(.undo)
            check("one turn undoes at once", f1.edit.magenta == -1, "\(f1.edit.magenta)")
            model.dial.onAction?(.press)
            check("dial press is 0", f1.edit.magenta == 0, "\(f1.edit.magenta)")
            model.perform(.undo)
            model.setting = .density
            model.perform(.setting(1))
            check("dial view skips what it hides", model.setting == .contrast, "\(model.setting)")
            model.setting = .magenta
            try? await Task.sleep(for: .seconds(1))
            await shot("4d-dial-view", width: 1180, height: 820)
            model.dialView = false
            model.perform(.zoom(3))
            check("zoom", abs(model.zoom.scale - 1.953) < 0.01, "\(model.zoom.scale)")
            model.perform(.next)
            check("next frame shows whole", model.zoom.scale == 1 && model.selected === f2)
            model.perform(.takePrevious)
            check("same as the previous frame", f2.edit == f1.edit)
            model.perform(.undo)
            model.select(0)
            model.perform(.reset)
            check("reset", f1.edit == EditSettings())
            model.perform(.undo)
            model.showHelp = true
            await shot("4e-help-keys", width: 1180, height: 820)
            model.dialView = true
            await shot("4f-help-dial", width: 1180, height: 820)
            model.dialView = false
            model.showHelp = false
        }
        model.select(0)
        model.select(1, modifiers: .command)
        try? await Task.sleep(for: .seconds(1))
        await shot("4b-two-selected", width: 1100, height: 720)
        let t0 = Date()
        let urls = await model.export(model.selectedScans, ExportOptions(formats: [.jpeg, .baseTIFF, .raw]), reveal: false)
        log(String(format: "export 2 frames × 3 formats: %.2f s", Date().timeIntervalSince(t0)))
        log("exported: \(urls.map(\.lastPathComponent))")
        do {
            // Settings survive a round trip (without touching the real preferences).
            var o = ExportOptions(formats: [.baseTIFF, .raw]); o.size = .edge2000; o.quality = 80
            let back = try? JSONDecoder().decode(ExportOptions.self, from: JSONEncoder().encode(o))
            log("export settings round trip: \(back == o ? "same" : "DIFFERENT")")
            model.select(0)
            model.tab = .export
            model.exportWholeRoll = true
            check("export tab counts the roll", model.exportFrames.count == model.rollScans.count, "\(model.exportFrames.count)")
            await shot("5b-export-tab")
            model.exportWholeRoll = false
            model.tab = .scan
            await shot("5c-scan-tab")
            model.tab = .edit
            picture("5d-film-stocks", FilmStockMenu(close: {}))
            picture("5e-apps", AppPicker(close: {}))
            let t1 = Date()
            let all = await model.export(model.rollScans, ExportOptions(formats: [.jpeg]), reveal: false)
            log(String(format: "export whole roll (%d scans) as JPEG: %d files in %.2f s", model.rollScans.count, all.count, Date().timeIntervalSince(t1)))
        }
        await shot("5-exported")
        // Strip 2: eject, the next strip goes in, its frames continue at 07 and its raw files sit
        // next to strip 1's instead of over them. The whole roll then has both strips.
        do {
            let before = model.rollScans.count
            let first = model.frames[0], original = first.full
            model.select(0)
            model.eject()
            await wait { model.stripNumber == 2 }
            check("only the strip in the scanner", model.selected.number == 7 && model.selectedFrames.map(\.number) == [7]
                  && model.mode == .working, model.selectedFrames.map(\.name).joined(separator: ","))
            model.exportWholeRoll = true
            check("the whole roll still exports", model.exportFrames.count == before, "\(model.exportFrames.count)")
            model.exportWholeRoll = false
            await shot("6-between-strips")
            model.previewSelected()
            try? await Task.sleep(for: .milliseconds(300))
            check("no preview without holder", model.holderIn || !model.previewRunning, "holder \(model.holderIn), running \(model.previewRunning)")
            await wait { model.stripNumber == 2 && model.holderIn }
            model.perform(.preview)
            await wait { model.previewedCount == 6 && !model.previewRunning }
            // Measure again with the blank frame 06 selected: its exposure must not become the roll's.
            model.select(5)
            model.measureExposureAgain()
            await wait({ model.previewRunning }, 5)
            await wait { !model.previewRunning }
            check("blank first", model.rollExposure == RGBExposure(r: 412, g: 980, b: 1240) && model.frames.allSatisfy(\.atRollExposure),
                  "\(String(describing: model.rollExposure)) " + model.frames.map { "\($0.name)=\($0.atRollExposure)" }.joined(separator: " "))
            await shot("7-strip-2")
            let reread = await first.loadFull()
            log("strip 1 frame 01 read back from its raw file: in memory \(first.full == nil ? "dropped" : "kept"), pixels " +
                (reread.map { r in original.map { r.width == $0.width && r.height == $0.height && r.data == $0.data } ?? false } == true ? "identical" : "DIFFERENT"))
            // Queue the whole strip: when it's done, the strip ejects by itself and strip 3 is next.
            model.autoEject = true
            model.addAllToQueue()
            model.perform(.scan)
            // Rename the roll while strip 2 scans: the folder moves, and the scans still
            // being saved land in the new one.
            await wait { model.frames[0].phase == .scanning }
            let oldFolder = model.rollFolder
            let renamed = await model.renameRoll(to: "Renamed")
            check("rename while scanning", renamed && !FileManager.default.fileExists(atPath: oldFolder.path)
                  && FileManager.default.fileExists(atPath: model.rollFolder.path), "\(renamed) → \(model.rollFolder.lastPathComponent)")
            await wait { model.stripNumber == 3 }
            check("rename keeps files", model.rollScans.allSatisfy { $0.rawURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false },
                  model.rollScans.map { $0.rawURL?.path ?? "nil" }.joined(separator: ","))
            do {
                try? FileManager.default.createDirectory(at: model.libraryRoot.appendingPathComponent("\(model.day) Taken"), withIntermediateDirectories: true)
                let refused = await model.renameRoll(to: "Taken")
                check("rename refused", !refused && model.rollName == "Renamed", model.rollName)
            }
            log("strip 2 done: ejected by itself → strip \(model.stripNumber), frames " + model.frames.map(\.name).joined(separator: ","))
            let raws = (try? FileManager.default.contentsOfDirectory(atPath: model.rollFolder.appendingPathComponent("Raw").path)) ?? []
            log("raw files " + raws.sorted().joined(separator: ","))
            check("names strip 2", raws.count == 10 && raws.sorted().last == "Test-0010_raw.tif", raws.sorted().joined(separator: ","))
            let all = await model.export(model.rollScans, ExportOptions(formats: [.baseTIFF]), reveal: false)
            log("whole roll after strip 2: \(before) + strip 2 → \(model.rollScans.count) scans, exported \(all.count) base TIFFs: " + all.map(\.lastPathComponent).joined(separator: ","))
        }
        do {
            let folder = model.rollFolder
            await wait { model.canStartNewRoll }
            model.newRoll()
            check("new roll", model.rollName == "Renamed 2" && model.allFrames.count == 6 && model.selected.number == 1 && model.rollExposure == nil
                  && FileManager.default.fileExists(atPath: folder.path), model.rollName)
        }
        // The update popup, as if build +2 were downloaded.
        Updater.shared.showForSelfTest(.ready(Updater.shared.currentBuild + 2), notes: [
            "Frame numbers continue across strips, so strip 2 no longer overwrites strip 1",
            "Focus once per strip and exposure once per roll",
            "Eject the strip by itself after its last frame",
        ])
        do {
            let r = ImageRenderer(content: UpdatePrompt().environment(model))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("6-update-popup.png"))
            }
        }
        Updater.shared.showForSelfTest(.idle)
        log("frames: " + model.frames.map { "\($0.name)=\($0.phase)\($0.skipped ? "/skip" : "")" }.joined(separator: " "))
        NSApp.terminate(nil)
    }

    /// Drags a slider for two seconds at 120 Hz and logs how the app keeps up:
    /// the worst main-thread stall, how often the big image changed, and how
    /// long the last change took to show. `roll` moves a roll-wide setting
    /// (all frames redraw) instead of the frame's own exposure.
    static func measureSlider(_ model: AppModel, roll: Bool) async {
        let f = model.selected
        var stall = 0.0, setCost = 0.0, updates = 0
        var last = f.positiveImage
        let ticks = 240
        for i in 0..<ticks {
            let t0 = Date()
            if roll {
                model.filmBase = model.filmBase.map { b in b.map { $0 + (i % 2 == 0 ? 0.001 : -0.001) } }
                model.rerenderAll()
            } else {
                var e = model.shownEdit
                e.exposure = Double(i % 100) - 50
                model.shownEdit = e
            }
            setCost = max(setCost, Date().timeIntervalSince(t0))
            let t1 = Date()
            try? await Task.sleep(for: .milliseconds(8))
            stall = max(stall, Date().timeIntervalSince(t1) - 0.008)
            if f.positiveImage !== last { updates += 1; last = f.positiveImage }
        }
        // How long until the image for the last value is on screen.
        let t2 = Date()
        while f.shownRender < f.requestedRender, Date().timeIntervalSince(t2) < 2 { try? await Task.sleep(for: .milliseconds(1)) }
        let settle = Date().timeIntervalSince(t2)
        let size = f.positiveImage.map { "\($0.width)×\($0.height)" } ?? "-"
        log(String(format: "slider %@: worst stall %.1f ms, worst set %.1f ms, %d image updates in %d ticks, last shown after %.1f ms, image %@",
                   roll ? "roll-wide" : "frame", stall * 1000, setCost * 1000, updates, ticks, settle * 1000, size))
    }

    /// Logs `check <name>: ok` or `check <name>: FAIL <detail>`; CI fails on any FAIL.
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        log("check \(name): " + (ok ? "ok" : "FAIL \(detail())"))
    }

    /// Checks of plain logic, no scanner needed.
    static func runChecks() {
        let p = NamePattern("2026-11-29-0001+")!
        check("pattern next", p.next == "2026-11-29-0001", p.next)
        check("pattern advance", p.advanced().text == "2026-11-29-0002+", p.advanced().text)
        check("pattern overflow", NamePattern("A-9999+")!.advanced().next == "A-10000", NamePattern("A-9999+")!.advanced().next)
        check("pattern invalid", NamePattern("2026-11-29") == nil && NamePattern("") == nil && NamePattern("a1+b2+") == nil)
        check("pattern suffix", NamePattern("Portra-07+-x")!.advanced().next == "Portra-08-x", NamePattern("Portra-07+-x")!.advanced().next)
        check("pattern skip", p.skipping(["2026-11-29-0001", "2026-11-29-0002"]).next == "2026-11-29-0003")
        check("pattern date", p.withDate("2026-12-01").text == "2026-12-01-0001+" && NamePattern("Roll-0004+")!.withDate("2026-12-01").text == "Roll-0004+")
        check("pattern default", NamePattern.defaultPattern(day: "2026-11-29").text == "2026-11-29-0001+")
        check("pattern no folders", NamePattern("Roll/0001+") == nil && NamePattern("a:0001+") == nil && NamePattern(".0001+") == nil)
        check("pattern too long", NamePattern("1234567890+") == nil && NamePattern("9223372036854775807+") == nil)
        check("roll names count on", AppModel.nextRollName("Roll 01") == "Roll 02" && AppModel.nextRollName("Roll 99") == "Roll 100"
              && AppModel.nextRollName("Texel") == "Texel 2")
        runInputChecks()
        check("commit only changes", !CommitField.shouldCommit("a", over: "a") && CommitField.shouldCommit("b", over: "a"))
    }

    /// The keys, and the Dial's buttons and knob in the order a real one sends them.
    static func runInputChecks() {
        func key(_ code: UInt16, _ m: NSEvent.ModifierFlags = []) -> Action? { Keys.action(code: code, flags: m) }
        check("keys", key(12) == .nudge(.cyan, 1) && key(0, .shift) == .nudge(.cyan, -5) && key(49) == .queue && key(36) == .next
              && key(36, .command) == .scan && key(6, .command) == .undo && key(6, [.command, .shift]) == .redo && key(124, .shift) == .extendNext
              && key(12, .command) == nil && Keys.action(code: 44, flags: .shift, characters: "?") == .help)

        typealias D = UlanziDial
        check("dial keys", D.input(keyCode: 79, flags: .function) == .turn(1) && D.input(keyCode: 9, flags: .control) == .button(.leftUpper)
              && D.input(keyCode: 6, flags: [.control, .shift]) == .button(.rightUpper) && D.input(keyCode: 6, flags: .control) == .button(.rightLower)
              && D.input(keyCode: 9, flags: .command) == nil && D.input(keyCode: 9, flags: []) == nil)

        var g = DialGestures(), now = 100.0, done: [Action] = []
        func after(_ seconds: Double) {
            let end = now + seconds
            while let due = g.due, due <= end { now = due + 1e-6; done += g.tick(now) }
            now = end
        }
        func press(_ b: DialButton, _ seconds: Double = 0.12) { done += g.press(b, now); after(seconds); done += g.release(b, now) }
        func expect(_ name: String, _ actions: [Action]) {
            after(2)
            check("dial \(name)", done == actions, "\(done)")
            done = []
            g = DialGestures()
        }
        for b in DialButton.allCases where b != .topMiddle { press(b); after(0.1) }
        expect("buttons", [.previous, .next, .setting(-1), .setting(1), .undo, .redo])
        for b in [DialButton.topRight, .rightUpper, .rightLower] { press(b, 1.5) }
        expect("hold", [.eject, .reset, .takePrevious])
        press(.topMiddle); after(1); press(.topMiddle); after(0.06); press(.topMiddle)
        expect("middle once, then twice", [.queue, .scan])
        done += g.press(.leftUpper, now); after(0.2); done += g.turn(1, now) + g.turn(-1, now); after(0.2); done += g.release(.leftUpper, now)
        done += g.turn(1, now) + g.pressKnob(now)
        expect("hold left and turn", [.zoom(1), .zoom(-1), .turn(1), .press])
        press(.leftUpper, 1.5)
        expect("change your mind about zooming", [])

        // The same numbers as the Server: three steps of density and two of cyan.
        var e = EditSettings(); e.cyan = 2; e.density = 3; e.magenta = -1
        let p = Converter.params(Converter.Analysis(lo: [0, 0, 0], hi: [1, 1, 1]), e, film: .color)
        check("corrections like the Server", zip(p.off, [-0.075, -0.03, -0.045] as [Float]).allSatisfy { abs($0 - $1) < 1e-6 }, "\(p.off)")
    }

    /// Checks on a second model in its own folder, away from the main run.
    static func runModelChecks(_ dir: URL) async {
        let root = dir.appendingPathComponent("Checks")
        do {
            let m = AppModel()
            m.persistNames = false
            m.libraryRoot = root.appendingPathComponent("Library")
            m.folder = root.appendingPathComponent("Export")
            try? FileManager.default.createDirectory(at: m.folder, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: m.folder.appendingPathComponent("Same-0001.jpg").path, contents: Data())
            m.namePattern = NamePattern("Same-0001+")!
            let f = Frame(number: 1, position: 1)
            m.assignName(f)
            check("names skip export folder", f.fileName == "Same-0002", f.fileName ?? "nil")
        }
        do {
            let m = AppModel()
            m.libraryRoot = root.appendingPathComponent("Library2")
            await m.beginSave()
            let rename = Task { await m.renameRoll(to: "Later") }
            try? await Task.sleep(for: .milliseconds(300))
            let early = m.rollName == "Later"
            m.endSave()
            let ok = await rename.value
            check("rename waits for first save", !early && ok && m.rollName == "Later", "early \(early), ok \(ok), name \(m.rollName)")
        }
    }

    static func log(_ s: String) {
        guard let dir = outputDir else { return }
        let url = dir.appendingPathComponent("log.txt")
        let line = Data((s + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line); try? h.close() }
        else { try? line.write(to: url) }
    }
}
