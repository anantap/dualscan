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

/// One section of the side panel: no card, a hairline under it.
struct PanelSection<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Hairline() }
    }
}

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

/// The head of the side panel: title, what's happening, and one big number.
struct HeadCard: View {
    let title: String
    let subtitle: String
    let status: [String]
    var busy = false
    let count: String
    let countSup: String

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.pixel(24)).foregroundStyle(Theme.text)
                Text(subtitle).font(.m).foregroundStyle(Theme.textDim)
            }
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(status.enumerated()), id: \.offset) { i, line in
                        HStack(spacing: 8) {
                            if i == 0 { StatusSquare(on: busy) } else { Color.clear.frame(width: 8, height: 8) }
                            Text(line)
                        }
                    }
                }
                .font(.s).foregroundStyle(Theme.textDim)
                Spacer(minLength: 0)
                HStack(alignment: .top, spacing: 4) {
                    Text(count).font(.pixel(48)).monospacedDigit().foregroundStyle(Theme.text)
                    CardKey(text: countSup)
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) { Hairline() }
    }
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

// MARK: - Segmented

/// An outlined pill; the chosen option sits on a white knob that slides to it.
struct Seg<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    var small = false
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, label in
                Button { withAnimation(Motion.slide) { selection = value } } label: {
                    Text(label)
                        .font(small ? .geist(12) : .pixel(14))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: small ? 24 : 32)
                        .foregroundStyle(selection == value ? Theme.bg : Theme.textDim)
                        .background {
                            if selection == value { Capsule().fill(Theme.text).matchedGeometryEffect(id: "pill", in: pill) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(small ? 2 : 4)
        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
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

// MARK: - Switch

/// An outlined pill with a knob: white on the right when on, grey on the left when off.
struct PillSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 16) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().strokeBorder(Theme.line, lineWidth: 1)
                    Circle().fill(configuration.isOn ? Theme.text : Theme.textDim).padding(4)
                }
                .frame(width: 40, height: 24)
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.m).foregroundStyle(Theme.text)
                if let detail { Dim(text: detail) }
            }
        }
        .toggleStyle(PillSwitch())
    }
}

// MARK: - Phase squares

/// Four squares per frame: preview, queued, scanned, exported.
/// White = done, blue = busy now, outlined = skipped.
struct PhaseDots: View {
    var filled: Int
    var busy: Int?
    var skipped = false
    var size: CGFloat = 6

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { i in
                Rectangle()
                    .fill(fill(i))
                    .overlay { if skipped { Rectangle().strokeBorder(Theme.textDim, lineWidth: 1) } }
                    .frame(width: size, height: size)
            }
        }
        .animation(Motion.fade, value: filled)
        .animation(Motion.fade, value: busy)
        .animation(Motion.fade, value: skipped)
    }

    private func fill(_ i: Int) -> Color {
        if skipped { return .clear }
        if busy == i { return Theme.accent }
        return i < filled ? Theme.text : Theme.faint
    }
}

/// What the scanner is doing, in the toolbar: text, a thin bar, and a button.
struct ProgressPill<Trailing: View>: View {
    let text: String
    let progress: Double
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 16) {
            StatusSquare()
            Text(text).font(.m).monospacedDigit()
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.line)
                Rectangle().fill(Theme.text).frame(width: 120 * min(1, max(0, progress)))
                    .animation(.linear(duration: 0.3), value: progress)
            }
            .frame(width: 120, height: 1)
            trailing
        }
        .foregroundStyle(Theme.text)
        .frame(height: 40)
    }
}

/// Looks like a text field and shows a folder; clicking it runs `open`
/// (in the export sheet: choose another folder).
struct FolderBox: View {
    let url: URL
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack {
                Text(url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1).truncationMode(.head)
                Spacer(minLength: 8)
                Image(systemName: "folder").font(.system(size: 13)).foregroundStyle(Theme.textDim)
            }
            .font(.m)
            .foregroundStyle(Theme.text)
            .frame(height: 40)
            .overlay(alignment: .bottom) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Choose a folder")
    }
}

/// A text field that hands its text over only on Return or when it loses focus,
/// so half-typed text never takes effect. It shows `value` again when that changes.
struct CommitField: View {
    let value: String
    /// False when the text can't be used; the field then shows `value` again.
    let commit: (String) async -> Bool
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $draft)
            .textFieldStyle(.plain)
            .font(.pixel(16))
            .foregroundStyle(Theme.text)
            .frame(height: 40)
            .overlay(alignment: .bottom) { Hairline() }
            .focused($focused)
            .onAppear { draft = value }
            .onChange(of: value) { if !focused { draft = value } }
            .onSubmit { hand() }
            .onChange(of: focused) { if !focused { hand() } }
    }

    /// Whether the field's text is new; leaving the field after Return hands nothing over twice.
    static func shouldCommit(_ draft: String, over value: String) -> Bool { draft != value }

    private func hand() {
        let text = draft
        let shown = value
        guard Self.shouldCommit(text, over: shown) else { return }
        Task { if !(await commit(text)) { draft = shown } }
    }
}

struct FieldBox: View {
    @Binding var text: String
    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .font(.pixel(16))
            .foregroundStyle(Theme.text)
            .frame(height: 40)
            .overlay(alignment: .bottom) { Hairline() }
    }
}
