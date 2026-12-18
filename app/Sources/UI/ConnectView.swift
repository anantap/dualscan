import SwiftUI

// MARK: - Connect and warm up

struct ConnectSteps: View {
    @Environment(AppModel.self) private var model
    enum StepState { case done, now, todo }

    var body: some View {
        @Bindable var model = model
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 24) {
                Spacer()
                VStack(spacing: 0) {
                    Hairline()
                    step(1, "Plug in the scanner and turn it on", detail: plugDetail, state: plugState)
                    step(2, "Warming up the lamp", detail: "Keep the film holder out for now", state: warmState,
                         trailing: warmTrailing(ctx.date))
                    step(3, "Calibrate", detail: "Needs an empty scanner", state: calState)
                    step(4, "Insert the film strip holder", detail: "Front door open to 35 mm, not all the way: fully open is for APS",
                         state: model.mode == .insertHolder ? .now : .todo)
                }
                .frame(width: 560)
                .animation(Motion.slide, value: model.connection)
                if case .failed(let msg) = model.connection {
                    VStack(spacing: 12) {
                        Text(msg).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                        Button("Try again") { model.retryConnection() }.chip()
                    }
                }
                if model.mode == .connecting {
                    HStack(spacing: 24) {
                        VStack(alignment: .leading, spacing: 0) {
                            CardKey(text: "Extra warm-up").frame(height: 16)
                            Options([(0, "None"), (2, "2 min"), (5, "5 min")], selection: $model.extraWarmupMinutes).frame(height: 32)
                        }
                        Spacer()
                        if case .warmingUp = model.connection {
                            Button("Skip the extra warm-up") { model.skipWarmup() }.chip()
                        }
                    }
                    .frame(width: 560)
                    .help("A longer warm-up keeps colour steadier across the roll")
                }
                if model.connection == .searching && !model.useSimulator {
                    Button("No scanner here? Use a simulated one") { model.useSimulator = true }.chip()
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var plugState: StepState { model.connection == .searching ? .now : .done }
    private var plugDetail: String {
        model.useSimulator && model.connection == .searching ? "Starting the simulator" : model.connection == .searching ? "Looking for a Dimage Scan Dual IV on USB" : "\(model.scanner?.displayName ?? "Scanner") is answering"
    }
    private var warmState: StepState {
        switch model.connection {
        case .searching: return .todo
        case .opening, .warmingUp: return .now
        default: return .done
        }
    }
    // The driver calibrates while it opens the scanner, and again when a holder goes in.
    private var calState: StepState {
        switch model.connection {
        case .searching, .opening: return .todo
        default: return .done
        }
    }

    private func warmTrailing(_ now: Date) -> String? {
        switch model.connection {
        case .opening:
            return clock(now.timeIntervalSince(model.warmupStarted ?? now))
        case .warmingUp(let until):
            return clock(until.timeIntervalSince(now)) + " left"
        default: return nil
        }
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func step(_ n: Int, _ title: String, detail: String, state: StepState, trailing: String? = nil) -> some View {
        HStack(spacing: 24) {
            Group {
                switch state {
                case .done: Image(systemName: "checkmark").font(.system(size: 13, weight: .regular)).foregroundStyle(Theme.textDim)
                case .now: StatusSquare()
                case .todo: Text("\(n)").font(.pixel(16)).foregroundStyle(Theme.textDim)
                }
            }
            .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                Dim(text: detail)
            }
            Spacer()
            if let trailing { Text(trailing).font(.pixel(24)) }
        }
        .padding(.vertical, 24)
        .overlay(alignment: .bottom) { Hairline() }
        .animation(Motion.fade, value: state)
        .opacity(state == .todo ? 0.55 : 1)
    }
}
