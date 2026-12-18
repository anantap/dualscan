import SwiftUI

/// The keys and the Dial, over the window.
struct HelpView: View {
    @Environment(AppModel.self) private var model
    @State var page: Page?
    enum Page { case keys, dial }

    private var shown: Page { page ?? (model.dialView ? .dial : .keys) }

    var body: some View {
        ZStack {
            Theme.bg.opacity(0.7).contentShape(Rectangle()).onTapGesture { model.showHelp = false }
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Options([(Page.keys, "Keyboard"), (.dial, "Dial")], selection: Binding(get: { shown }, set: { page = $0 })).frame(height: 40)
                    Spacer()
                    Button("Close") { model.showHelp = false }.chip()
                }
                if shown == .keys { keys } else { dial }
            }
            .padding(24)
            .frame(width: 800)
            .background(RoundedRectangle(cornerRadius: 24).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.line, lineWidth: 1))
        }
    }

    private var keys: some View {
        HStack(alignment: .top, spacing: 24) {
            ForEach(Keys.list, id: \.0) { title, rows in
                VStack(alignment: .leading, spacing: 0) {
                    CardKey(text: title).frame(height: 24)
                    ForEach(rows, id: \.0) { key, text in
                        HStack(spacing: 8) {
                            Text(key).font(.pixel(14)).frame(width: 72, alignment: .leading)
                            Text(text).font(.geist(13)).foregroundStyle(Theme.textDim).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .frame(height: 32)
                        .overlay(alignment: .top) { Hairline() }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var dial: some View {
        VStack(spacing: 24) {
            DialDrawing().frame(width: 560, height: 360)
            Dim(text: model.dial.connected
                ? "Connected. While Dual Scan is in front, the Dial works here and not on the volume."
                : "Slide the switch under the Dial to a channel that's free, 1, 2 or 3, and pair it in Bluetooth settings. Without a Dial the keyboard stands in: ↑ ↓ pick a setting, + and − turn, 0 presses.")
                .multilineTextAlignment(.center).frame(maxWidth: 520)
            HStack(spacing: 8) {
                if !model.dial.connected {
                    Button("Bluetooth settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
                    }
                    .chip(.primary)
                }
                Button(model.dialView ? "Back to sliders" : "Use Dial view") { model.dialView.toggle() }.chip()
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The Dial and what its buttons do, as on the Server's help.
struct DialDrawing: View {
    var body: some View {
        Canvas { ctx, _ in
            let line = GraphicsContext.Shading.color(Theme.textDim)
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
                ctx.stroke(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: line, lineWidth: 1)
            }
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ style: StrokeStyle = StrokeStyle(lineWidth: 1)) {
                ctx.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: line, style: style)
            }
            func path(_ p: [(CGFloat, CGFloat)]) {
                ctx.stroke(Path { q in q.addLines(p.map { CGPoint(x: $0.0, y: $0.1) }) }, with: line, lineWidth: 1)
            }
            rect(170, 90, 220, 186, 16)
            for x in [186, 253, 320] as [CGFloat] { rect(x, 102, 54, 14, 3) }
            for y in [146, 198] as [CGFloat] {
                path([(170, y), (164, y), (164, y + 38), (170, y + 38)])
                path([(390, y), (396, y), (396, y + 38), (390, y + 38)])
                path([(164, y + 19), (152, y + 19)])
                path([(396, y + 19), (408, y + 19)])
            }
            circle(280, 194, 62); circle(280, 194, 50); circle(260, 172, 11)
            circle(280, 194, 56, StrokeStyle(lineWidth: 8, dash: [1, 3]))
            path([(213, 102), (213, 78), (100, 50)]); path([(280, 102), (280, 50)]); path([(347, 102), (347, 78), (460, 50)])
            path([(280, 256), (280, 304)])
            func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ a: UnitPoint = .center, dim: Bool = false) {
                ctx.draw(Text(s).font(.pixel(14)).foregroundStyle(dim ? Theme.textDim : Theme.text), at: CGPoint(x: x, y: y - 5), anchor: a)
            }
            text("Previous frame", 100, 36)
            text("Preview, then queue", 280, 18); text("2× Scan", 280, 38, dim: true)
            text("Next frame", 460, 16); text("Hold: eject", 460, 36, dim: true)
            text("Setting up", 144, 170, .trailing); text("Setting down", 144, 222, .trailing)
            text("Undo", 416, 160, .leading); text("Hold: reset frame", 416, 180, .leading, dim: true)
            text("Redo", 416, 212, .leading); text("Hold: same as last", 416, 232, .leading, dim: true)
            text("Turn", 120, 328); text("Change value", 120, 348, dim: true)
            text("Press", 280, 328); text("Back to 0", 280, 348, dim: true)
            text("Hold left + turn", 440, 328); text("Zoom", 440, 348, dim: true)
        }
        .accessibilityLabel("The Ulanzi Dial and what its buttons do")
    }
}
