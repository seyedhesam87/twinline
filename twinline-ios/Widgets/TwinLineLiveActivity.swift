import ActivityKit
import WidgetKit
import SwiftUI

private let accent = Color(red: 0.06, green: 0.46, blue: 0.43)

private extension TwinLineAttributes.ContentState {
    var inCall: Bool { callState != nil }
    var showsCode: Bool { !inCall && code != nil }

    var batterySymbol: String {
        let level = battery ?? 0
        if charging { return "battery.100.bolt" }
        switch level {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    var batteryColor: Color {
        if charging { return .green }
        if let battery, battery <= 15 { return .red }
        return .primary
    }

    /// The line shown in the middle while there is a call or a code.
    var headline: String {
        if inCall {
            let title = callTitle ?? ""
            return title.isEmpty ? "-" : title
        }
        return code ?? device
    }

    var detail: Text {
        switch callState ?? "" {
        case "ringing": return Text("Incoming call")
        case "active": return Text("On a call")
        default:
            if !linked { return Text("Out of reach") }
            if code != nil { return Text(verbatim: codeFrom ?? "") }
            return Text("Linked")
        }
    }
}

private struct ConnectionGlyph: View {
    let linked: Bool
    var body: some View {
        Image(systemName: linked ? "link.circle.fill" : "link.slash.circle.fill")
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(linked ? accent : .secondary)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(linked ? "Connected" : "Disconnected")
    }
}

private struct ActivityGlyph: View {
    let state: TwinLineAttributes.ContentState
    var body: some View {
        Group {
            if state.callState == "ringing" {
                Image(systemName: "phone.arrow.down.left.fill").foregroundStyle(.green)
                    .symbolEffect(.pulse, options: .repeating, isActive: true)
            } else if state.callState == "active" {
                Image(systemName: "phone.fill").foregroundStyle(.green)
            } else if state.code != nil {
                Image(systemName: "lock.shield.fill").foregroundStyle(accent)
            } else {
                ConnectionGlyph(linked: state.linked)
            }
        }
        .accessibilityHidden(false)
    }
}

private struct BatteryBadge: View {
    let state: TwinLineAttributes.ContentState
    var showsText = true

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: state.linked ? state.batterySymbol : "antenna.radiowaves.left.and.right.slash")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(state.linked ? state.batteryColor : .secondary)
                .contentTransition(.symbolEffect(.replace))
            if showsText, state.linked, let battery = state.battery {
                Text("\(battery)")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
    }
}

private struct SignalBars: View {
    let sim: TwinLineAttributes.SimSignal

    var body: some View {
        Image(systemName: sim.inService ? "cellularbars" : "antenna.radiowaves.left.and.right.slash", variableValue: sim.inService ? Double(sim.level) / 4 : 0)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(sim.inService ? (sim.level <= 1 ? Color.orange : Color.primary) : Color.secondary)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(sim.inService ? "SIM \(sim.slot + 1), signal \(sim.level) of 4" : "SIM \(sim.slot + 1), no service")
    }
}

private struct SimRow: View {
    let sim: TwinLineAttributes.SimSignal
    var showCarrier = true

    var body: some View {
        HStack(spacing: 6) {
            Text("SIM \(sim.slot + 1)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(accent)
            SignalBars(sim: sim)
                .font(.caption)
            if showCarrier || !sim.inService {
                Text(sim.inService ? (sim.carrier.isEmpty ? " " : sim.carrier) : String(localized: "No service"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct CallTimer: View {
    let start: Date

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .frame(width: 56, alignment: .trailing)
    }
}

private struct LockScreenView: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if state.showBattery { BatteryBadge(state: state).font(.headline) }
                if state.showDevice { Text(state.device).font(.subheadline).lineLimit(1) }
                Spacer()
                ForEach(state.showSignal ? state.sims : [], id: \.slot) { sim in
                    HStack(spacing: 3) {
                        Text("\(sim.slot + 1)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accent)
                        SignalBars(sim: sim)
                    }
                }
            }
            if state.inCall || state.showsCode {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.headline)
                            .font(state.showsCode ? Font.system(.title2, design: .monospaced).bold() : Font.title3.weight(.semibold))
                            .lineLimit(1)
                        state.detail
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if state.callState == "active", let start = state.callStart {
                        CallTimer(start: start).font(.title3)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    state.detail.font(.subheadline).foregroundStyle(.secondary)
                    if state.showSignal && state.showCarrier {
                        ForEach(state.sims, id: \.slot) { sim in
                            Text(sim.carrier).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding()
        .animation(.smooth, value: state)
    }
}

private struct CompactTrailing: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        if state.callState == "active", let start = state.callStart {
            CallTimer(start: start).font(.caption).frame(width: 46)
        } else if state.callState == "ringing" {
            Image(systemName: "phone.arrow.down.left.fill")
                .foregroundStyle(.green)
                .symbolEffect(.pulse, options: .repeating, isActive: true)
        } else if let code = state.code {
            HStack(spacing: 3) {
                Image(systemName: "lock.shield.fill").foregroundStyle(accent)
                Text(code).font(Font.system(.caption, design: .monospaced).bold())
            }
            .contentTransition(.numericText())
        } else if state.showSignal {
            HStack(spacing: 2) {
                ForEach(state.sims.prefix(2), id: \.slot) { SignalBars(sim: $0).font(.caption2) }
            }
        } else if state.showBattery {
            EmptyView()
        }
    }
}

struct TwinLineLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TwinLineAttributes.self) { context in
            LockScreenView(state: context.state)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if state.callState != nil || state.code != nil {
                        ActivityGlyph(state: state)
                    } else if state.showBattery {
                        BatteryBadge(state: state).font(.title3)
                    } else {
                        ConnectionGlyph(linked: state.linked)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if state.callState == "active", let start = state.callStart {
                        CallTimer(start: start).font(.title3)
                    } else if state.showDevice {
                        Text(state.device).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    if state.inCall || state.showsCode {
                        VStack(spacing: 2) {
                            Text(state.headline)
                                .font(state.showsCode ? Font.system(.title2, design: .monospaced).bold() : Font.headline)
                                .lineLimit(1)
                            if state.showsCode {
                                Label("Verification code", systemImage: "lock.shield.fill")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Label(state.linked ? "Connected" : "Disconnected", systemImage: state.linked ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(state.linked ? .green : .secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if state.inCall || state.showsCode {
                            state.detail.font(.subheadline).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 16) {
                            if state.sims.isEmpty {
                                state.detail.font(.caption).foregroundStyle(.secondary)
                            }
                            if state.showSignal {
                                ForEach(state.sims, id: \.slot) { SimRow(sim: $0, showCarrier: state.showCarrier) }
                            }
                        }
                    }
                }
            } compactLeading: {
                if state.callState != nil || state.code != nil {
                    ActivityGlyph(state: state)
                } else if state.showBattery {
                    BatteryBadge(state: state)
                } else {
                    ConnectionGlyph(linked: state.linked)
                }
            } compactTrailing: {
                CompactTrailing(state: state)
            } minimal: {
                if state.callState != nil || state.code != nil {
                    ActivityGlyph(state: state)
                } else if state.showBattery {
                    BatteryBadge(state: state, showsText: false)
                } else {
                    ConnectionGlyph(linked: state.linked)
                }
            }
            .keylineTint(accent)
        }
    }
}
