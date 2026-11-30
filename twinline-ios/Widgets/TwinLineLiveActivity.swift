import ActivityKit
import WidgetKit
import SwiftUI

// MARK: - Palette

private let accent = Color(red: 0.06, green: 0.46, blue: 0.43)
private let accentBright = Color(red: 0.10, green: 0.78, blue: 0.72)
private let warn = Color(red: 1.0, green: 0.62, blue: 0.18)
private let danger = Color(red: 0.98, green: 0.28, blue: 0.32)

// MARK: - State helpers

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
        if let battery, battery <= 15 { return danger }
        if let battery, battery <= 30 { return warn }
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

    var linkColor: Color {
        guard linked else { return danger }
        return signalQuality == "weak" ? warn : .green
    }

    var worstSignal: Int? { sims.map(\.level).min() }

    var ticker: String? {
        guard !inCall, !showsCode else { return nil }
        guard let lastFrom, let lastText, !lastText.isEmpty else { return nil }
        return lastFrom + ": " + lastText
    }
}

// MARK: - Glyphs

/// The connection glyph: a filled dot that changes colour with the link quality.
private struct ConnectionGlyph: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        ZStack {
            Circle()
                .fill(state.linkColor.opacity(0.20))
                .frame(width: 26, height: 26)
            Image(systemName: state.linked ? (state.signalQuality == "weak" ? "wifi.exclamationmark" : "wifi") : "wifi.slash")
                .font(.system(size: 13, weight: .bold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(state.linkColor)
                .contentTransition(.opacity)
        }
        .accessibilityLabel(Text(state.linked ? "Connected" : "Disconnected"))
    }
}

/// The glyph on the leading side of the island: a call, a code, or the link.
private struct ActivityGlyph: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        Group {
            if state.callState == "ringing" {
                Image(systemName: "phone.arrow.down.left.fill")
                    .foregroundStyle(.green)
                    .symbolEffect(.pulse, options: .repeating, isActive: true)
            } else if state.callState == "active" {
                Image(systemName: "phone.fill").foregroundStyle(.green)
            } else if state.code != nil {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(accentBright)
                    .symbolEffect(.bounce, value: state.code)
            } else {
                ConnectionGlyph(state: state)
            }
        }
        .font(.system(size: 17, weight: .semibold))
    }
}

/// A slim battery pill drawn by hand so the fill level is easy to read at a glance.
private struct BatteryPill: View {
    let state: TwinLineAttributes.ContentState
    var showsText = true

    var body: some View {
        if state.linked {
            HStack(spacing: 4) {
                ZStack(alignment: .leading) {
                    Capsule()
                        .strokeBorder(state.batteryColor.opacity(0.45), lineWidth: 1.2)
                        .frame(width: 24, height: 11)
                    if let battery = state.battery {
                        Capsule()
                            .fill(state.batteryColor.gradient)
                            .frame(width: max(2, 22 * CGFloat(battery) / 100), height: 8)
                            .padding(.leading, 1.5)
                            .animation(.smooth, value: battery)
                    }
                    if state.charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 6, weight: .black))
                            .foregroundStyle(.white)
                            .offset(x: 9)
                    }
                }
                if showsText, let battery = state.battery {
                    Text("\(battery)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(state.batteryColor)
                        .contentTransition(.numericText())
                }
            }
            .accessibilityLabel(Text(state.battery.map { "Battery \($0) percent" } ?? "Battery"))
        } else {
            Image(systemName: "bolt.slash.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

/// Four hand-drawn signal bars: prettier and more legible than the SF symbol at island size.
private struct SignalBars: View {
    let sim: TwinLineAttributes.SimSignal
    var tint: Color?

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(fillColor(index))
                    .frame(width: 2.4, height: 4 + CGFloat(index) * 2.2)
            }
        }
        .frame(height: 11, alignment: .bottom)
        .animation(.smooth, value: sim.level)
        .accessibilityLabel(Text(sim.inService ? "SIM \(sim.slot + 1), signal \(sim.level) of 4" : "SIM \(sim.slot + 1), no service"))
    }

    private func fillColor(_ index: Int) -> Color {
        guard sim.inService, index < sim.level else { return Color.secondary.opacity(0.28) }
        let base = tint ?? (sim.level <= 1 ? warn : (sim.level == 2 ? accentBright : accentBright))
        return base
    }
}

private struct SimRow: View {
    let sim: TwinLineAttributes.SimSignal
    var showCarrier = true

    var body: some View {
        HStack(spacing: 5) {
            Text("\(sim.slot + 1)")
                .font(.system(size: 9, weight: .black, design: .rounded))
                .foregroundStyle(accentBright)
                .frame(width: 12, height: 12)
                .background(accentBright.opacity(0.16), in: Circle())
            SignalBars(sim: sim)
            if showCarrier {
                Text(sim.inService ? (sim.carrier.isEmpty ? " " : sim.carrier) : String(localized: "No service"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct CallTimer: View {
    let start: Date
    var size: CGFloat = 13

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.green)
            .multilineTextAlignment(.trailing)
            .frame(width: size * 4.2, alignment: .trailing)
    }
}

private struct UnreadBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 9, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 14, minHeight: 14)
                .background(Capsule().fill(Color.red.gradient))
                .contentTransition(.numericText())
                .accessibilityLabel(Text("\(count) unread"))
        }
    }
}

// MARK: - Lock Screen

private struct LockScreenView: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if state.inCall || state.showsCode {
                feature
            } else {
                idle
            }
            footer
        }
        .padding(14)
        .animation(.smooth, value: state)
    }

    private var header: some View {
        HStack(spacing: 8) {
            ConnectionGlyph(state: state)
            if state.showDevice {
                Text(state.device)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            UnreadBadge(count: state.unread)
            Spacer()
            if state.showBattery { BatteryPill(state: state).font(.caption) }
            if state.showSignal {
                HStack(spacing: 5) {
                    ForEach(state.sims.prefix(2), id: \.slot) { sim in
                        HStack(spacing: 2) {
                            Text("\(sim.slot + 1)")
                                .font(.system(size: 8, weight: .black, design: .rounded))
                                .foregroundStyle(accentBright)
                            SignalBars(sim: sim)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var feature: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if state.showsCode {
                        Image(systemName: "lock.shield.fill").foregroundStyle(accentBright)
                    }
                    Text(state.headline)
                        .font(state.showsCode ? Font.system(.title2, design: .monospaced).bold() : Font.title3.weight(.semibold))
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
                state.detail
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if state.callState == "active", let start = state.callStart {
                CallTimer(start: start, size: 18)
            } else if state.callState == "ringing" {
                Image(systemName: "phone.arrow.down.left.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                    .symbolEffect(.pulse, options: .repeating, isActive: true)
            }
        }
    }

    private var idle: some View {
        HStack(spacing: 6) {
            if let ticker = state.ticker {
                Image(systemName: "text.bubble.fill")
                    .font(.caption2)
                    .foregroundStyle(accentBright)
                Text(ticker)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if state.showSignal && state.showCarrier {
                ForEach(state.sims, id: \.slot) { sim in
                    Text(sim.carrier).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                state.detail.font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var footer: some View {
        HStack(spacing: 8) {
            if let since = state.linkedSince {
                Label {
                    Text(timerInterval: since...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "link")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            }
            if state.pendingScheduled > 0 {
                Label("\(state.pendingScheduled)", systemImage: "clock.badge.checkmark")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(warn)
            }
            Spacer()
            if state.codesWaiting > 0 && state.showsCode == false {
                Label("Code ready", systemImage: "lock.shield")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(accentBright)
            }
        }
    }
}

// MARK: - Dynamic Island

private struct CompactTrailing: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        if state.callState == "active", let start = state.callStart {
            CallTimer(start: start, size: 12)
        } else if state.callState == "ringing" {
            Image(systemName: "phone.arrow.down.left.fill")
                .foregroundStyle(.green)
                .symbolEffect(.pulse, options: .repeating, isActive: true)
        } else if let code = state.code {
            HStack(spacing: 3) {
                Image(systemName: "lock.shield.fill").foregroundStyle(accentBright)
                Text(code)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .contentTransition(.numericText())
            }
        } else if state.showSignal && !state.sims.isEmpty {
            HStack(spacing: 4) {
                ForEach(state.sims.prefix(2), id: \.slot) { SignalBars(sim: $0) }
            }
        } else if state.showBattery {
            BatteryPill(state: state, showsText: false)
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
                expanded(state)
            } compactLeading: {
                ActivityGlyph(state: state)
            } compactTrailing: {
                CompactTrailing(state: state)
            } minimal: {
                ActivityGlyph(state: state)
            }
            .keylineTint(state.linkColor)
            .widgetURL(URL(string: "twinline://open"))
        }
    }

    // MARK: Expanded island

    private func expanded(_ state: TwinLineAttributes.ContentState) -> DynamicIslandExpandedContent<some View> {
        DynamicIslandExpandedRegion(.leading) {
            HStack(spacing: 6) {
                ActivityGlyph(state: state)
                if state.callState != "active" {
                    UnreadBadge(count: state.unread)
                }
            }
        }
        DynamicIslandExpandedRegion(.trailing) {
            if state.callState == "active", let start = state.callStart {
                CallTimer(start: start, size: 15)
            } else if state.showBattery {
                BatteryPill(state: state)
            }
        }
        DynamicIslandExpandedRegion(.center) {
            VStack(spacing: 1) {
                Text(state.headline)
                    .font(state.showsCode ? Font.system(.title3, design: .monospaced).bold() : Font.headline)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                if state.showsCode {
                    Label("Verification code", systemImage: "lock.shield.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(accentBright)
                } else if state.inCall {
                    state.detail.font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text(state.device)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        DynamicIslandExpandedRegion(.bottom) {
            VStack(spacing: 7) {
                if let ticker = state.ticker {
                    HStack(spacing: 5) {
                        Image(systemName: "text.bubble.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(accentBright)
                        Text(ticker)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                HStack(spacing: 10) {
                    if state.showSignal {
                        ForEach(state.sims.prefix(2), id: \.slot) { SimRow(sim: $0, showCarrier: state.showCarrier) }
                    } else if state.showDevice {
                        Text(state.device).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if state.pendingScheduled > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "clock.badge.checkmark").font(.system(size: 9))
                            Text("\(state.pendingScheduled)").font(.system(size: 10, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(warn)
                    }
                    if state.codesWaiting > 0 && !state.showsCode {
                        Image(systemName: "lock.shield").font(.system(size: 10)).foregroundStyle(accentBright)
                    }
                    if let since = state.linkedSince {
                        Text(timerInterval: since...Date.distantFuture, countsDown: false)
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .animation(.smooth, value: state.ticker)
        }
    }
}
