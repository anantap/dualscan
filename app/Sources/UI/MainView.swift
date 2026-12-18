import SwiftUI

/// The same layout as Dual Scan server: a top bar; the photo with its tools and the strip under
/// it; and a right column with Edit, Scan and Export and the main button.
struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            TopBar().frame(height: 64)
            Hairline()
            if model.mode == .working {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        PhotoView().padding(.vertical, 8)
                        PhotoTools().frame(height: 64)
                        Hairline()
                        StripView().frame(height: 124)
                    }
                    .padding(.trailing, 16)
                    Hairline(vertical: true)
                    SideColumn().frame(width: 304).padding(.leading, 16)
                }
            } else {
                ConnectSteps()
            }
        }
        .padding(.horizontal, 16)
        .background(Theme.bg)
        .overlay { if model.showHelp { HelpView() } }
        .ignoresSafeArea()
        .font(.m)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .sheet(isPresented: Binding(get: { Updater.shared.promptShown }, set: { Updater.shared.promptShown = $0 })) {
            UpdatePrompt()
        }
        .modifier(KeyboardCommands())
        .onAppear { model.startDial() }
        .alert("Dual Scan", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
        .alert("Start a new roll?", isPresented: $model.confirmNewRoll) {
            Button("New roll") { model.newRoll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The raw scans stay in “\(model.rollFolder.lastPathComponent)”. Corrections you haven't exported are lost.")
        }
    }
}

/// Which big state the window is in.
enum Mode { case connecting, insertHolder, working }

extension AppModel {
    /// Once there are pictures you keep working on them, also while the next strip isn't in yet.
    var mode: Mode {
        if hasPreviews || !earlierScans.isEmpty { return .working }
        if connection != .ready { return .connecting }
        return holderIn ? .working : .insertHolder
    }

    /// Dial view comes and goes with the Dial; you can still switch by hand in between.
    func startDial() {
        dial.onAction = { [weak self] in self?.perform($0) }
        dial.onConnection = { [weak self] on in
            guard let self else { return }
            dialView = on
            if !shownCorrections.contains(where: { $0.key == self.setting }) { setting = .cyan }
            tell(on ? "Ulanzi Dial connected. This is Dial view." : "Ulanzi Dial disconnected. Back to sliders.")
        }
        if SelfTest.outputDir == nil { dial.start() }
    }
}

// MARK: - Top bar

struct TopBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            // The window's own buttons sit here.
            Color.clear.frame(width: 72)
            Cell(label: "Roll", pad: 16) {
                CommitField(value: model.rollName, commit: { await model.renameRoll(to: $0) }, size: 18, line: false)
                    .frame(width: 136)
            }
            Cell(label: "Film", pad: 16) { Options(FilmType.allCases.map { ($0, $0.label) }, selection: $model.film, spacing: 12) }
            if model.film != .slide { FilmBaseCell() }
            Cell(label: model.scanner?.displayName ?? "Scanner", pad: 16) { Text(model.statusText) }
            if model.dial.connected || model.dialView {
                Button { model.perform(.dialView) } label: {
                    Cell(label: model.dial.connected ? "Ulanzi Dial" : "Dial view", pad: 16) {
                        Text(model.dialView ? "On" : "Off").foregroundStyle(model.dialView ? Theme.text : Theme.off)
                    }
                }
                .buttonStyle(.plain)
                .help("Dial view (L)")
            }
            Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture())
            HStack(spacing: 8) {
                if model.mode == .working { reconnect }
                Button { model.showHelp.toggle() } label: { Text("?").frame(width: 16) }
                    .chip(height: 48).help("Keys and Dial (?)").accessibilityLabel("Help")
                Button("New roll") {
                    if model.rollScans.isEmpty { model.newRoll() } else { model.confirmNewRoll = true }
                }
                .chip(height: 48)
                .disabled(!model.canStartNewRoll)
                .opacity(model.canStartNewRoll ? 1 : 0.4)
            }
        }
    }

    /// The connecting screen stays away once there are pictures, so its buttons live here.
    @ViewBuilder private var reconnect: some View {
        switch model.connection {
        case .failed: Button("Try again") { model.retryConnection() }.chip(.primary, height: 48)
        case .warmingUp: Button("Skip the extra warm-up") { model.skipWarmup() }.chip(height: 48)
        default: EmptyView()
        }
    }
}

/// The roll's film base: measured, picked in the photo, or a saved film stock.
struct FilmBaseCell: View {
    @Environment(AppModel.self) private var model
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Cell(label: "Film base", pad: 16) {
                HStack(spacing: 8) {
                    Text(model.filmBaseLabel).frame(maxWidth: 160).fixedSize()
                    Image(systemName: "chevron.down").font(.system(size: 9)).foregroundStyle(Theme.textDim)
                }
            }
        }
        .buttonStyle(.plain)
        .help("Saved film stocks")
        .popover(isPresented: $open, arrowEdge: .bottom) { FilmStockMenu(close: { open = false }) }
    }
}

extension AppModel {
    var filmBaseLabel: String {
        switch baseSource {
        case .measured: return "Measured"
        case .picked: return "Picked"
        case .stock(let n): return n
        }
    }
}

struct FilmStockMenu: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State private var naming = false
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardKey(text: "Saved film stocks").frame(height: 40)
            ForEach(model.savedStocks.keys.sorted(), id: \.self) { stock in
                row(stock, on: model.baseSource == .stock(stock), base: model.savedStocks[stock]) { model.useStock(stock) }
            }
            row("Measure from this roll", on: model.baseSource == .measured, base: nil) { model.resetBase() }
            Hairline()
            if naming {
                HStack(spacing: 8) {
                    TextField("Portra 400", text: $name).textFieldStyle(.plain).font(.pixel(18)).focused($focused)
                        .onSubmit(save)
                        .accessibilityLabel("Film stock")
                    Button("Save", action: save).chip(.primary)
                        .disabled(trimmed.isEmpty).opacity(trimmed.isEmpty ? 0.4 : 1)
                }
                .padding(.top, 12)
                .onAppear { focused = true }
            } else {
                HStack(spacing: 8) {
                    Button("Save as film stock…") { naming = true }.chip()
                        .disabled(model.filmBase == nil).opacity(model.filmBase == nil ? 0.4 : 1)
                    if case .stock(let stock) = model.baseSource {
                        Button("Forget") { model.deleteStock(stock) }.chip().help("Forget \(stock)")
                    }
                }
                .padding(.top, 12)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 16, bottom: 16, trailing: 16))
        .frame(width: 320)
        .background(Theme.bg)
        .font(.m).foregroundStyle(Theme.text)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private func save() {
        guard !trimmed.isEmpty else { return }
        model.saveStock(trimmed)
        close()
    }

    private func row(_ title: String, on: Bool, base: [Double]?, choose: @escaping () -> Void) -> some View {
        Button { choose(); close() } label: {
            HStack(spacing: 12) {
                if on { StatusSquare() } else { Color.clear.frame(width: 8, height: 8) }
                Text(title).font(.pixel(18)).lineLimit(1).foregroundStyle(on ? Theme.text : Theme.textDim)
                Spacer(minLength: 0)
                if let base { Rectangle().fill(Self.color(base)).frame(width: 24, height: 16) }
            }
            .frame(height: 48)
            .overlay(alignment: .top) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// How the bare film looks on a light table.
    private static func color(_ b: [Double]) -> Color {
        let c = b.map { pow(pow(10, -$0) / pow(10, -b.min()!), 1 / 2.2) }
        return Color(red: c[0], green: c[1], blue: c[2])
    }
}

// MARK: - Strip

struct StripView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Button(model.selectMode ? "Done" : "Select") { model.selectMode.toggle() }
                .chip(model.selectMode ? .on : .normal, height: 48)
                .help("Click frames to select several, or use ⌘ and ⇧")
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.allFrames) { f in
                            if model.stripNumber > 1, f.number % 6 == 1 || f === model.allFrames.first {
                                CardKey(text: "Strip \((f.number - 1) / 6 + 1)").padding(.horizontal, 4)
                            }
                            FrameThumb(frame: f).id(f.number)
                        }
                    }
                    .padding(2)
                }
                .onChange(of: model.selectedNumber) { withAnimation(Motion.slide) { proxy.scrollTo(model.selectedNumber) } }
            }
            let canEject = model.holderIn && model.canPreview
            Button { model.perform(.eject) } label: { Image(systemName: "eject").font(.system(size: 14)).frame(width: 16) }
                .chip(height: 48)
                .disabled(!canEject).opacity(canEject ? 1 : 0.4)
                .help("Eject the film holder (⇧⌘E)").accessibilityLabel("Eject the film holder")
        }
        .frame(maxHeight: .infinity)
    }
}

struct FrameThumb: View {
    @Environment(AppModel.self) private var model
    let frame: Frame

    var body: some View {
        let current = model.selectedNumber == frame.number
        let selected = model.selection.contains(frame.number)
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                if let img = frame.positiveThumb ?? frame.negativeThumb {
                    Color.clear.overlay { Image(decorative: img, scale: 1).resizable().scaledToFill() }.clipped()
                } else {
                    Rectangle().strokeBorder(Theme.line, lineWidth: 1)
                }
            }
            .frame(width: 100, height: 67)
            .overlay { if frame.skipped { Rectangle().strokeBorder(Theme.line, lineWidth: 1) } }
            .opacity(frame.skipped ? 0.35 : 1)
            .overlay { if selected, model.selection.count > 1 { Rectangle().strokeBorder(Theme.text, lineWidth: 1).padding(-1) } }
            HStack(spacing: 5) {
                if current { StatusSquare() }
                Text(frame.name + (frame.edit == EditSettings() ? "" : " ±")).font(.pixel(18))
                    .foregroundStyle(selected ? Theme.text : frame.skipped ? Theme.off : Theme.textDim)
                Spacer(minLength: 0)
                CardKey(text: frame.note)
            }
            .frame(width: 100, height: 24)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            let flags = NSEvent.modifierFlags
            model.select(frame, modifiers: flags.contains(.shift) ? .shift : flags.contains(.command) || model.selectMode ? .command : [])
        }
        .contextMenu {
            if !frame.isScanned {
                Button(frame.skipped ? "Don't skip this frame" : "Skip this frame") {
                    frame.skipped.toggle()
                    if frame.skipped { model.removeFromQueue(frame) }
                }
                .disabled(frame.phase == .scanning)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frame \(frame.name), \(frame.skipped ? "skipped" : frame.phase.label)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

extension Frame {
    /// One word under its thumbnail.
    var note: String {
        if skipped { return "Skip" }
        switch phase {
        case .empty, .previewed: return ""
        case .previewing: return "Read"
        case .queued: return "Queue"
        case .scanning: return "\(Int(progress * 100))%"
        case .scanned: return "Done"
        case .exported: return "Saved"
        }
    }
}
