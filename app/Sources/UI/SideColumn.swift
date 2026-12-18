import SwiftUI

/// Edit, Scan and Export, with the main button always at the bottom right.
struct SideColumn: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                tab(.edit, "Edit")
                Spacer()
                tab(.scan, "Scan")
                Spacer()
                tab(.export, "Export")
            }
            .frame(height: 64)
            Hairline()
            switch model.tab {
            case .edit: EditPane()
            case .scan: ScrollView(showsIndicators: false) { ScanPane() }
            case .export: ScrollView(showsIndicators: false) { ExportPane() }
            }
            Spacer(minLength: 0)
            if model.tab == .export { ExportButtons().padding(.vertical, 16) } else { ScanButton().padding(.vertical, 16) }
        }
    }

    private func tab(_ t: AppModel.Tab, _ name: String) -> some View {
        let on = model.tab == t
        return Button { model.tab = t } label: {
            HStack(spacing: 8) {
                if on { StatusSquare() }
                Text(name).font(.pixel(18)).foregroundStyle(on ? Theme.text : Theme.textDim)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Edit

struct EditPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let shown = model.selected.display != nil
        VStack(spacing: 0) {
            ForEach(Correction.Group.allCases, id: \.self) { g in
                CardKey(text: g.rawValue).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 16).padding(.bottom, 4)
                ForEach(model.shownCorrections.filter { $0.group == g }) { c in
                    CorrectionRow(correction: c, steps: shown ? c.steps(in: model.selected.edit) : nil)
                    if model.dialView, model.setting == c.key {
                        BigScale(correction: c, steps: shown ? c.steps(in: model.selected.edit) : 0)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// A setting with its ruler. The value is what's under the white line; drag the ruler to move it.
struct CorrectionRow: View {
    @Environment(AppModel.self) private var model
    let correction: Correction
    /// Nil when there's no photo yet.
    let steps: Int?

    var body: some View {
        let on = model.setting == correction.key
        HStack(spacing: 8) {
            if on { StatusSquare() } else { Color.clear.frame(width: 8, height: 8) }
            Text(correction.label.uppercased()).font(.geist(11)).tracking(0.9).lineLimit(1).fixedSize()
                .foregroundStyle(on ? Theme.text : Theme.textDim)
                .frame(width: 92, alignment: .leading)
            if model.dialView { Spacer(minLength: 0) } else { Ruler(steps: steps ?? 0).stepDrag(correction, 8) }
            Text(steps.map(Correction.signed) ?? "–").font(.pixel(18))
                .foregroundStyle((steps ?? 0) == 0 ? Theme.off : Theme.text)
                .frame(width: 40, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, minHeight: 24, maxHeight: model.dialView ? 56 : 48)
        .overlay(alignment: .top) { Hairline() }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.change(correction.key) { _ in 0 } }
        .simultaneousGesture(TapGesture().onEnded { model.setting = correction.key })
        .help("Double-click: back to 0")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(correction.label)
        .accessibilityValue(steps.map(Correction.signed) ?? "No photo")
        .accessibilityAdjustableAction { model.nudge(correction.key, $0 == .increment ? 1 : -1) }
    }
}

/// Ticks every step, longer every five, under a white line that stays in the middle.
struct Ruler: View {
    let steps: Int
    var body: some View {
        Canvas { ctx, size in
            let mid = (size.width / 2).rounded(), reach = Int(size.width / 16) + 1
            for k in (steps - reach)...(steps + reach) {
                let five = k % 5 == 0, h: CGFloat = five ? 12 : 6
                ctx.fill(Path(CGRect(x: mid + CGFloat(k - steps) * 8, y: size.height - h, width: 1, height: h)),
                         with: .color(five ? Theme.textDim : .white.opacity(0.3)))
            }
        }
        .mask { FadedEdges() }
        .overlay(alignment: .bottom) { Rectangle().fill(.white).frame(width: 1, height: 20) }
        .frame(height: 20)
    }
}

struct FadedEdges: View {
    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 32)
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 32)
        }
    }
}

/// Dial view's scale: like Ukur's slide rule, it moves under the line as you turn.
struct BigScale: View {
    let correction: Correction
    let steps: Int

    var body: some View {
        ZStack {
            track(Theme.textDim).mask { FadedEdges() }
            track(Theme.text).mask { Rectangle().frame(width: 44) }
            VStack { Spacer(); Rectangle().fill(.white).frame(width: 1, height: 16) }
        }
        .frame(height: 64)
        .padding(.bottom, 8)
        .clipped()
        .contentShape(Rectangle())
        .stepDrag(correction, 48)
        .accessibilityHidden(true)
    }

    private func track(_ color: Color) -> some View {
        Track(steps: CGFloat(steps), range: correction.steps, color: color).animation(Motion.slide, value: steps)
    }

    private struct Track: View, Animatable {
        var steps: CGFloat
        let range: ClosedRange<Int>
        let color: Color
        var animatableData: CGFloat { get { steps } set { steps = newValue } }

        var body: some View {
            Canvas { ctx, size in
                let mid = (size.width / 2).rounded()
                for v in range where abs(CGFloat(v) - steps) < size.width / 96 + 1 {
                    let x = mid + (CGFloat(v) - steps) * 48
                    ctx.draw(Text(Correction.signed(v)).font(.pixel(24)).foregroundStyle(color), at: CGPoint(x: x, y: 16))
                    ctx.fill(Path(CGRect(x: x, y: size.height - 8, width: 1, height: 8)), with: .color(Theme.textDim))
                    guard v < range.upperBound else { continue }
                    for q in 1..<4 {
                        ctx.fill(Path(CGRect(x: x + CGFloat(q) * 12, y: size.height - 4, width: 1, height: 4)), with: .color(.white.opacity(0.3)))
                    }
                }
            }
        }
    }
}

/// A scale moves with the pointer, and the value is what comes under the line.
private struct StepDrag: ViewModifier {
    @Environment(AppModel.self) private var model
    let correction: Correction
    let points: CGFloat
    @State private var from: Int?

    func body(content: Content) -> some View {
        content.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 2)
            .onChanged { d in
                let start = from ?? correction.steps(in: model.selected.edit)
                from = start
                let v = start - Int((d.translation.width / points).rounded())
                model.change(correction.key, group: "drag \(correction.key)") { _ in v }
            }
            .onEnded { _ in from = nil })
    }
}

private extension View {
    func stepDrag(_ c: Correction, _ points: CGFloat) -> some View { modifier(StepDrag(correction: c, points: points)) }
}

// MARK: - Scan

struct ScanPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let s = model.shownSettings
        VStack(spacing: 0) {
            PaneRow(label: "Settings for") {
                Options([(AppModel.Scope.roll, "Whole roll"), (.frame, model.selection.count > 1 ? "\(model.selection.count) frames" : "This frame")],
                        selection: Binding(get: { model.settingsScope }, set: { model.setSettingsScope($0) }))
            }
            PaneRow(label: "Resolution, dpi") { Options([(800, "800"), (1600, "1600"), (3200, "3200")], selection: $model.shownSettings.dpi) }
            PaneRow(label: "Auto exposure") {
                HStack {
                    onOff($model.shownSettings.autoExposure)
                    Spacer()
                    if s.autoExposure {
                        let can = model.canPreview && model.previewedCount > 0
                        Button("Measure again") { model.measureExposureAgain() }
                            .chip(height: 32, small: true)
                            .help("Measures on the selected frame and previews the strip again")
                            .disabled(!can).opacity(can ? 1 : 0.4)
                    }
                }
            }
            if s.autoExposure {
                Dim(text: model.rollExposure.map { "R \($0.r) · G \($0.g) · B \($0.b), the same for the whole roll" } ?? "Measured on the first preview")
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 8) { exposure("Red", \.r); exposure("Green", \.g); exposure("Blue", \.b) }
            }
            PaneRow(label: "Autofocus, a few seconds per frame") { onOff($model.shownSettings.autofocus) }
            PaneRow(label: "Multi-sample, about 3× slower") { onOff($model.shownSettings.multiSample) }
        }
    }

    private func onOff(_ b: Binding<Bool>) -> some View { Options([(true, "On"), (false, "Off")], selection: b) }

    private func exposure(_ label: String, _ kp: WritableKeyPath<RGBExposure, Int>) -> some View {
        BarSlider(label: label,
                  value: Binding(get: { Double(model.shownSettings.exposure[keyPath: kp]) },
                                 set: { model.shownSettings.exposure[keyPath: kp] = Int($0) }),
                  range: 54...2033, defaultValue: 100, format: { String(Int($0)) }, step: 1)
    }
}

/// Preview, then Scan, and while the scanner runs: how far it is, and Stop or Pause.
struct ScanButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let n = model.queue.count, preview = model.framesToPreview.count
        if model.previewRunning {
            MainButton(words: ["Stop", "\(min(model.previewDone + 1, model.previewTotal)) / \(model.previewTotal)"],
                       progress: model.activeFrame?.progress ?? 0) { model.stopPreview() }
        } else if model.queueRunning {
            // A frame that is still being saved counts as done: the scanner is past it.
            let a = model.activeFrame
            let done = model.frames.filter { $0.isScanned || ($0.phase == .scanning && $0 !== a) }.count
            MainButton(words: [model.pauseRequested ? "Pausing…" : "Pause", a == nil ? "" : "\(done + 1) / \(done + n + 1)"],
                       progress: a?.progress ?? 1, enabled: !model.pauseRequested) { model.pauseQueue() }
        } else if preview > 0, n == 0 || model.selectedToPreview.count == model.selection.count {
            MainButton(words: ["Preview \(preview) frame\(preview == 1 ? "" : "s")"], enabled: model.canPreview) { model.previewSelected() }.help("P")
        } else {
            MainButton(words: [n == 0 ? "Scan" : "Scan \(n) frame\(n == 1 ? "" : "s")"], enabled: n > 0 && model.canPreview) { model.perform(.scan) }.help("⌘Return")
        }
    }
}

// MARK: - Export

struct ExportPane: View {
    @Environment(AppModel.self) private var model
    @State private var badPattern = false
    @State private var bytes: Int?

    var body: some View {
        @Bindable var model = model
        let n = model.selection.count, frames = model.exportFrames
        VStack(spacing: 0) {
            PaneRow(label: "Frames") {
                Options([(false, n > 1 ? "\(n) frames" : "This frame"), (true, "Whole roll")], selection: $model.exportWholeRoll)
            }
            PaneRow(label: "Format, one or more") {
                Options([(ExportOptions.Format.jpeg, "JPEG"), (.baseTIFF, "TIFF 16"), (.raw, "Raw")],
                        isOn: { model.exportOptions.formats.contains($0) },
                        choose: { model.exportOptions.formats.formSymmetricDifference([$0]) })
            }
            if model.exportOptions.formats.contains(.jpeg) {
                PaneRow(label: "Long side, px") {
                    Options([(ExportOptions.Size.full, "Full"), (.edge3000, "3000"), (.edge2000, "2000")], selection: $model.exportOptions.size)
                }
                PaneRow(label: "JPEG quality") {
                    Options([(80.0, "80"), (92, "92"), (100, "100")], selection: $model.exportOptions.quality)
                }
            }
            PaneRow(label: "Export to", height: 56) {
                HStack(spacing: 12) {
                    Button { model.revealFolder() } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(model.folder.lastPathComponent).font(.pixel(16)).lineLimit(1).truncationMode(.middle)
                            Text(model.folder.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(.s).foregroundStyle(Theme.textDim).lineLimit(1).truncationMode(.middle)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Show in Finder")
                    Spacer(minLength: 0)
                    Button("Change") { model.chooseFolder() }.chip()
                }
            }
            PaneRow(label: "File names, for the next scans") {
                CommitField(value: model.namePattern.text, commit: { text in
                    let p = NamePattern(text.trimmingCharacters(in: .whitespaces))
                    badPattern = p == nil
                    if let p { model.namePattern = p }
                    return p != nil
                }, line: false)
            }
            Dim(text: badPattern ? "Needs a number followed by +, like 0001+" : sizeText(frames.count))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: [model.exportOptions.hashValue, frames.count, frames.first?.number ?? 0]) {
            bytes = nil
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            bytes = await model.estimatedBytes(frames, model.exportOptions)
        }
    }

    private func sizeText(_ n: Int) -> String {
        guard n > 0, let bytes, bytes > 0 else { return " " }
        return (model.exportOptions.formats.contains(.jpeg) ? "About " : "") + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

struct ExportButtons: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false

    var body: some View {
        let n = model.exportFrames.count
        let can = n > 0 && model.exportProgress == nil
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                Button { if let t = model.openTarget { model.openExport(in: t) } else { choosing = true } } label: {
                    Text(model.openTarget.map { "Open in \($0.name)" } ?? "Open in…").lineLimit(1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                Button { choosing = true } label: {
                    Image(systemName: "chevron.down").font(.system(size: 10)).foregroundStyle(Theme.textDim)
                        .frame(width: 48).frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .accessibilityLabel("Choose another app")
                .popover(isPresented: $choosing, arrowEdge: .leading) { AppPicker(close: { choosing = false }) }
            }
            .buttonStyle(.plain)
            .font(.pixel(16))
            .padding(.leading, 24)
            .frame(height: 56)
            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
            .disabled(!can).opacity(can ? 1 : 0.4)
            if let p = model.exportProgress {
                MainButton(words: ["Exporting", "\(min(p.done + 1, p.total)) / \(p.total)"], progress: Double(p.done) / Double(max(1, p.total))) {}
                    .allowsHitTesting(false)
            } else {
                MainButton(words: [n == 0 ? "Nothing scanned yet" : "Export \(n) frame\(n == 1 ? "" : "s")"],
                           enabled: can && !model.exportOptions.formats.isEmpty) { model.exportNow() }.help("⌘E")
            }
        }
    }
}

struct AppPicker: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardKey(text: "Open in").frame(height: 40)
            ForEach(OpenTarget.installed) { t in
                row(t.name, t.wantsRaw ? "Gets the raw scan" : "Gets a 16-bit TIFF with your correction") { model.openExport(in: t) }
            }
            row("Other app…", "Gets a 16-bit TIFF with your correction") { model.openExportInOtherApp() }
        }
        .padding(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .frame(width: 296)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
    }

    private func row(_ name: String, _ detail: String, _ action: @escaping () -> Void) -> some View {
        Button { close(); action() } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.pixel(18)).lineLimit(1)
                Dim(text: detail)
            }
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .overlay(alignment: .top) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
