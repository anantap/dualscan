import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            // The strip sits in the same column as the stage, so it is exactly as wide.
            VStack(spacing: 0) {
                StageView()
                Hairline()
                StripView()
                    .padding(EdgeInsets(top: 16, leading: 24, bottom: 24, trailing: 24))
            }
            Hairline(vertical: true)
            SidePanel()
                .frame(width: 360)
        }
        .background(Theme.bg.ignoresSafeArea())
        .font(.m)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showExport) { ExportSheet() }
        .sheet(isPresented: Binding(get: { Updater.shared.promptShown }, set: { Updater.shared.promptShown = $0 })) {
            UpdatePrompt()
        }
        .modifier(KeyboardCommands())
        .alert("Dual Scan", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }
}

/// Which big state the window is in.
enum Mode { case connecting, insertHolder, working }

extension AppModel {
    var mode: Mode {
        if connection != .ready { return .connecting }
        return holderIn || hasPreviews ? .working : .insertHolder
    }
}

// MARK: - Strip

struct StripView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var outline

    var body: some View {
        HStack(spacing: 16) {
            ForEach(Array(model.frames.enumerated()), id: \.element.id) { i, f in
                let active = model.selection.contains(i) && model.mode == .working
                FrameThumb(frame: f, active: active)
                    .overlay {
                        if active {
                            Rectangle()
                                .strokeBorder(Theme.text, lineWidth: 1)
                                .padding(-4)
                                .matchedGeometryEffect(id: model.selection.count == 1 ? "one" : "frame-\(i)", in: outline)
                        }
                    }
                    .onTapGesture {
                        let flags = NSEvent.modifierFlags
                        var mods: EventModifiers = []
                        if flags.contains(.command) { mods.insert(.command) }
                        if flags.contains(.shift) { mods.insert(.shift) }
                        model.select(i, modifiers: mods)
                    }
                    .contextMenu {
                        Button(f.skipped ? "Don't skip this frame" : "Skip this frame") {
                            f.skipped.toggle()
                            if f.skipped { model.removeFromQueue(f) }
                        }
                        .disabled(f.phase == .scanning)
                    }
            }
        }
        .animation(Motion.slide, value: model.selection)
    }
}

struct FrameThumb: View {
    @Environment(AppModel.self) private var model
    let frame: Frame
    let active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if let img = frame.isScanned || model.showPositivePreview ? (frame.positiveThumb ?? frame.negativeThumb) : frame.negativeThumb {
                    Image(decorative: img, scale: 1).resizable().scaledToFill()
                } else {
                    Rectangle().strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .aspectRatio(3 / 2, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipped()
            .opacity(frame.skipped ? 0.35 : 1)

            HStack {
                Text(frame.name).font(.pixel(12)).foregroundStyle(active ? Theme.text : Theme.textDim)
                Spacer()
                PhaseDots(filled: frame.phase.filledDots, busy: frame.phase.busyDot, skipped: frame.skipped)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frame \(frame.name), \(frame.skipped ? "skipped" : frame.phase.label)")
        .accessibilityAddTraits(.isButton)
    }
}
