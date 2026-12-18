import SwiftUI

/// The selected frame. Pinch or Z zooms; drag moves it.
struct PhotoView: View {
    @Environment(AppModel.self) private var model
    @State private var pinchFrom: CGFloat?
    @State private var dragged = CGSize.zero

    var body: some View {
        let f = model.selected
        GeometryReader { g in
            ZStack {
                if let img = shown(f) {
                    let fit = min(g.size.width / CGFloat(img.width), g.size.height / CGFloat(img.height))
                    let size = CGSize(width: CGFloat(img.width) * fit, height: CGFloat(img.height) * fit)
                    let z = model.zoom
                    Image(decorative: img, scale: 1).resizable().interpolation(.high)
                        .frame(width: size.width * z.scale, height: size.height * z.scale)
                        .onTapGesture { p in
                            guard model.picking != nil else { return }
                            model.pick(atUnit: CGPoint(x: p.x / (size.width * z.scale), y: p.y / (size.height * z.scale)))
                        }
                        .offset(z.offset)
                        .onContinuousHover { phase in
                            if case .active = phase, model.picking != nil { NSCursor.crosshair.set() } else { NSCursor.arrow.set() }
                        }
                        .onAppear { measure(size, g.size) }
                        .onChange(of: size) { measure(size, g.size) }
                        .onChange(of: g.size) { measure(size, g.size) }
                } else {
                    Text(emptyText(f)).foregroundStyle(Theme.textDim).multilineTextAlignment(.center).frame(maxWidth: 420)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(MagnifyGesture()
                .onChanged { v in
                    let from = pinchFrom ?? model.zoom.scale
                    pinchFrom = from
                    model.zoom.zoom(to: from * v.magnification,
                                    at: CGPoint(x: v.startLocation.x - g.size.width / 2, y: v.startLocation.y - g.size.height / 2))
                }
                .onEnded { _ in pinchFrom = nil })
            .simultaneousGesture(DragGesture(minimumDistance: 4)
                .onChanged { v in
                    guard model.zoom.scale > 1 else { return }
                    model.zoom.move(by: CGSize(width: v.translation.width - dragged.width, height: v.translation.height - dragged.height))
                    dragged = v.translation
                }
                .onEnded { _ in dragged = .zero })
            .overlay(alignment: .bottom) { hint.padding(.bottom, 16) }
        }
    }

    @ViewBuilder private var hint: some View {
        let text = model.picking == .base ? "Click bare, unexposed film"
            : model.picking == .neutral ? "Click something that should be grey or white" : model.notice
        if let text {
            Text(text).font(.geist(14))
                .padding(.horizontal, 20).frame(height: 40)
                .background(Capsule().fill(Theme.bg.opacity(0.85)))
                .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
        }
    }

    private func measure(_ photo: CGSize, _ window: CGSize) {
        var z = model.zoom
        z.photo = photo
        z.window = window
        z.move(by: .zero)
        model.zoom = z
    }

    private func emptyText(_ f: Frame) -> String {
        if f.phase == .previewing { return "Reading frame \(f.name)…" }
        if !model.holderIn {
            return "Insert the next strip. Open the front door only to the 35 mm position: fully open is for APS, and then the scanner ignores the holder."
        }
        return "Not previewed yet"
    }

    private func shown(_ f: Frame) -> CGImage? {
        // Until the stage-size render lands, the thumbnail stands in.
        model.showNegative ? f.negativeImage : f.positiveImage ?? f.positiveThumb ?? f.negativeImage
    }
}

/// What you do to this frame, under the photo.
struct PhotoTools: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let f = model.selected
        let shown = !model.editTargets.isEmpty
        let add = model.selectedToQueue.count, remove = model.selectedInQueue.count
        HStack(spacing: 0) {
            Cell(label: "Frame", first: true) { Text("\(f.position) / 6") }
            ToolCell(label: "Queue", value: add == 0 && remove > 0 ? "Remove" : add > 1 ? "Add \(add)" : "Add",
                     enabled: add + remove > 0) { model.perform(.queue) }.help("Space")
            ToolCell(label: "Frame", value: model.skipUndoes ? "Unskip" : "Skip", enabled: !model.skippable.isEmpty) { model.perform(.skip) }.help("X")
            ToolCell(label: "Turn", value: "Left", enabled: shown) { model.perform(.rotateLeft) }.help("[")
            ToolCell(label: "Show", value: "Negative", on: model.showNegative, enabled: shown) { model.perform(.negative) }.help("B")
            if model.film != .slide {
                ToolCell(label: "Pick", value: "Film base", on: model.picking == .base, enabled: shown) { pick(.base) }
                    .help("Click bare film in the photo")
            }
            ToolCell(label: "Pick", value: "Grey", on: model.picking == .neutral, enabled: shown) { pick(.neutral) }
                .help("Click something that should be grey or white")
            ToolCell(label: "Copy", value: "To all", enabled: shown) { model.copyEditToAll() }.help("This correction on every frame of the strip")
            ToolCell(label: "Edit", value: "Reset", enabled: shown) { model.perform(.reset) }.help("⌫")
            Spacer(minLength: 0)
        }
    }

    private func pick(_ p: AppModel.Picking) { model.picking = model.picking == p ? nil : p }
}
