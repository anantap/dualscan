import SwiftUI

// MARK: - Motion

/// Short, so a click takes effect at once and only the picture catches up.
enum Motion {
    /// Something moving to a new place: the toggle pill, the frame outline, the step highlight.
    static let slide = Animation.snappy(duration: 0.22)
    /// Something changing in place: dots, panels.
    static let fade = Animation.easeOut(duration: 0.2)
}

// MARK: - Sections

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Theme.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// A section's name: small, grey, uppercase.
struct CardKey: View {
    let text: String
    var body: some View { Text(text.uppercased()).font(.geist(11)).tracking(0.9).foregroundStyle(Theme.textDim) }
}

struct Dim: View {
    let text: String
    var body: some View { Text(text).font(.s).foregroundStyle(Theme.textDim) }
}

/// An 8 × 8 square: blue when something is busy, grey when it's idle.
struct StatusSquare: View {
    var on = true
    var size: CGFloat = 8
    var body: some View { Rectangle().fill(on ? Theme.accent : Theme.textDim).frame(width: size, height: size) }
}

// MARK: - Buttons

/// Pills: the main one white with black text, the rest outlined.
/// `on` is an outlined pill that's switched on: white, like the main one.
struct ChipStyle: ButtonStyle {
    enum Kind { case normal, on, primary }
    var kind: Kind = .normal
    var height: CGFloat = 40
    var wide = false
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        let filled = kind != .normal
        configuration.label
            .font(.pixel(small ? 12 : 14))
            .lineLimit(1)
            .padding(.horizontal, small ? 12 : 16)
            .frame(height: height)
            .frame(maxWidth: wide ? .infinity : nil)
            .foregroundStyle(filled ? Theme.bg : Theme.text)
            .background(Capsule().fill(background(configuration.isPressed)))
            .overlay { if !filled { Capsule().strokeBorder(Theme.line, lineWidth: 1) } }
            .contentShape(Capsule())
    }

    private func background(_ pressed: Bool) -> Color {
        switch kind {
        case .normal: return pressed ? .white.opacity(0.08) : .clear
        case .on: return Theme.text
        // Like Ukur's Measure: the main button flashes blue when pressed.
        case .primary: return pressed ? Theme.accent : Theme.text
        }
    }
}

extension View {
    func chip(_ kind: ChipStyle.Kind = .normal, wide: Bool = false, height: CGFloat = 40, small: Bool = false) -> some View {
        buttonStyle(ChipStyle(kind: kind, height: height, wide: wide, small: small))
    }
}

// MARK: - Slider

/// Label and value on one line, a hairline under them with a square handle.
/// The part between the default and the value is drawn white, and the handle
/// turns blue once it's off the default. Drag anywhere on it; double-click resets.
struct BarSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var defaultValue: Double = 0
    var format: (Double) -> String = { String(format: "%+.0f", $0) }
    var step: Double = 1

    var body: some View {
        let on = abs(value - defaultValue) > step / 2
        VStack(spacing: 8) {
            HStack {
                Text(label).font(.m).foregroundStyle(Theme.text)
                Spacer()
                Text(format(value)).font(.pixel(14)).foregroundStyle(on ? Theme.text : Theme.textDim)
            }
            GeometryReader { g in
                let w = g.size.width
                let x = w * unit(value), x0 = w * unit(defaultValue)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.line).frame(height: 1)
                    Rectangle().fill(Theme.text).frame(width: abs(x - x0), height: 1).offset(x: min(x, x0))
                    if defaultValue > range.lowerBound {
                        Rectangle().fill(Theme.textDim).frame(width: 1, height: 8).offset(x: x0)
                    }
                    Rectangle().fill(on ? Theme.accent : Theme.text)
                        .frame(width: 8, height: 8)
                        .offset(x: min(max(0, x - 4), w - 8))
                }
                .frame(height: 8)
            }
            .frame(height: 8)
        }
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { g in
                Color.clear.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                        let f = d.location.x / max(1, g.size.width)
                        let raw = range.lowerBound + min(1, max(0, f)) * (range.upperBound - range.lowerBound)
                        value = (raw / step).rounded() * step
                    })
                    .onTapGesture(count: 2) { value = defaultValue }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { dir in
            value = min(range.upperBound, max(range.lowerBound, value + (dir == .increment ? step : -step) * 5))
        }
    }

    private func unit(_ v: Double) -> CGFloat {
        CGFloat((v - range.lowerBound) / (range.upperBound - range.lowerBound))
    }
}

// MARK: - Cells and options

/// A small grey label over a value in Geist Pixel: the top bar and the tools under the photo.
struct Cell<Value: View>: View {
    let label: String
    var first = false
    var pad: CGFloat = 12
    @ViewBuilder var value: Value
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardKey(text: label).frame(height: 16)
            value.font(.pixel(18)).frame(height: 24)
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, first ? 0 : pad).padding(.trailing, pad)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .leading) { if !first { Hairline(vertical: true) } }
        .contentShape(Rectangle())
    }
}

/// A cell you press. `on` marks the tool that's active with a blue square.
struct ToolCell: View {
    let label: String
    let value: String
    var on = false
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Cell(label: label) {
                HStack(spacing: 8) {
                    if on { StatusSquare() }
                    Text(value)
                }
                .foregroundStyle(enabled ? Theme.text : Theme.off)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("\(label) \(value)")
    }
}

/// Choices next to each other, only words: the chosen one white, the rest grey.
struct Options<T: Hashable>: View {
    let options: [(T, String)]
    let isOn: (T) -> Bool
    let choose: (T) -> Void
    var spacing: CGFloat = 16

    init(_ options: [(T, String)], selection: Binding<T>, spacing: CGFloat = 16) {
        self.options = options
        self.spacing = spacing
        isOn = { $0 == selection.wrappedValue }
        choose = { selection.wrappedValue = $0 }
    }

    init(_ options: [(T, String)], isOn: @escaping (T) -> Bool, choose: @escaping (T) -> Void) {
        self.options = options
        self.isOn = isOn
        self.choose = choose
    }

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(options, id: \.0) { value, label in
                Button { choose(value) } label: {
                    Text(label).font(.pixel(18)).lineLimit(1).fixedSize()
                        .foregroundStyle(isOn(value) ? Theme.text : Theme.off)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn(value) ? .isSelected : [])
            }
        }
    }
}

/// One thing to set in the right column: its name, a hairline, and the choices.
struct PaneRow<Content: View>: View {
    let label: String
    var height: CGFloat = 48
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardKey(text: label).frame(height: 16).padding(.top, 16).padding(.bottom, 8)
            Hairline()
            content.frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        }
    }
}

/// The big button at the bottom right. With `progress` it fills from the left, and the words
/// turn black where it's filled.
struct MainButton: View {
    let words: [String]
    var progress: Double?
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if let progress {
                    Capsule().fill(Theme.bg)
                    label.foregroundStyle(Theme.text)
                    ZStack {
                        Capsule().fill(Theme.text)
                        label.foregroundStyle(Theme.bg)
                    }
                    .mask(alignment: .leading) {
                        GeometryReader { g in Rectangle().frame(width: g.size.width * min(1, max(0, progress))) }
                    }
                    .animation(.linear(duration: 0.3), value: progress)
                    Capsule().strokeBorder(Theme.line, lineWidth: 1)
                } else {
                    Capsule().fill(Theme.text)
                    label.foregroundStyle(Theme.bg)
                }
            }
            .frame(height: 72)
            .contentShape(Capsule())
        }
        .buttonStyle(FlashStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(words.joined(separator: " "))
    }

    private var label: some View {
        HStack {
            ForEach(Array(words.enumerated()), id: \.offset) { i, w in
                if i > 0 { Spacer() }
                Text(w).monospacedDigit()
            }
        }
        .font(.pixel(20))
        .lineLimit(1)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Like Ukur's Measure: the main button flashes blue when pressed.
struct FlashStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.overlay { if configuration.isPressed { Capsule().fill(Theme.accent).opacity(0.6) } }
    }
}

/// A text field that hands its text over only on Return or when it loses focus,
/// so half-typed text never takes effect. It shows `value` again when that changes.
struct CommitField: View {
    let value: String
    /// False when the text can't be used; the field then shows `value` again.
    let commit: (String) async -> Bool
    var size: CGFloat = 16
    var line = true
    @State private var draft = ""
    /// Only a text field while you type in it. One that's always there takes the keyboard
    /// when the window opens, and then no key does what it should.
    @State private var typing = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if typing {
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onAppear { draft = value; focused = true }
                    .onSubmit { typing = false; hand() }
                    .onExitCommand { typing = false }
                    .onChange(of: focused) { if !focused, typing { typing = false; hand() } }
            } else {
                Button { typing = true } label: {
                    Text(value).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help("Click to change")
            }
        }
        .font(.pixel(size))
        .foregroundStyle(Theme.text)
        .frame(height: line ? 40 : 24)
        .overlay(alignment: .bottom) { if line { Hairline() } }
    }

    /// Whether the field's text is new; leaving the field after Return hands nothing over twice.
    static func shouldCommit(_ draft: String, over value: String) -> Bool { draft != value }

    private func hand() {
        let text = draft
        let shown = value
        guard Self.shouldCommit(text, over: shown) else { return }
        Task { _ = await commit(text) }
    }
}

