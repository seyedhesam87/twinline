import ActivityKit
import WidgetKit
import SwiftUI

// MARK: Colors

private let teal = Color(red: 0.10, green: 0.80, blue: 0.70)
private let violet = Color(red: 0.62, green: 0.48, blue: 1.0)
private let callGreen = Color(red: 0.25, green: 0.86, blue: 0.45)
private let warnOrange = Color(red: 1.0, green: 0.62, blue: 0.20)
private let alertRed = Color(red: 1.0, green: 0.35, blue: 0.33)

private extension TwinLineAttributes.ContentState {
    var inCall: Bool { callState != nil }
    var showsCode: Bool { !inCall && code != nil }
    var lowBattery: Bool { (battery ?? 100) <= 15 && !charging }

    /// One color that describes what the island is about right now. It also drives the glow.
    var tint: Color {
        if inCall { return callGreen }
        if showsCode { return violet }
        if !linked { return warnOrange }
        if lowBattery && showBattery { return alertRed }
        if charging && showBattery { return callGreen }
        return teal
    }

    var batteryColor: Color {
        guard let battery else { return teal }
        if charging { return callGreen }
        if battery <= 15 { return alertRed }
        if battery <= 35 { return warnOrange }
        return callGreen
    }

    /// How many of the three plain items (battery, signal, name) are switched on.
    var plainCount: Int {
        (showBattery && battery != nil ? 1 : 0) + (showSignal && !sims.isEmpty ? 1 : 0) + (showDevice ? 1 : 0)
    }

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

// MARK: Pieces

/// Round gauge: the ring fills with the charge and changes color with it.
private struct BatteryRing: View {
    let state: TwinLineAttributes.ContentState
    var size: CGFloat = 22
    var showsValue = false

    var body: some View {
        let level = Double(state.battery ?? 0) / 100
        ZStack {
            Circle().stroke(state.batteryColor.opacity(0.22), lineWidth: size * 0.14)
            Circle()
                .trim(from: 0, to: state.linked ? max(0.04, level) : 0)
                .stroke(
                    AngularGradient(colors: [state.batteryColor.opacity(0.55), state.batteryColor], center: .center),
                    style: StrokeStyle(lineWidth: size * 0.14, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            if !state.linked {
                Image(systemName: "bolt.slash.fill")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(warnOrange)
            } else if state.charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.46, weight: .bold))
                    .foregroundStyle(callGreen)
            } else if showsValue, let battery = state.battery {
                Text("\(battery)")
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: state.batteryColor.opacity(0.45), radius: size * 0.16)
    }
}

/// A battery drawn by hand so it can have the right color and fill.
private struct BatteryPill: View {
    let state: TwinLineAttributes.ContentState
    var width: CGFloat = 46

    var body: some View {
        let height = width * 0.5
        let level = CGFloat(state.battery ?? 0) / 100
        HStack(spacing: 2) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                    .fill(.white.opacity(0.12))
                RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                    .fill(LinearGradient(
                        colors: [state.batteryColor, state.batteryColor.opacity(0.7)],
                        startPoint: .top, endPoint: .bottom))
                    .frame(width: max(height * 0.5, (width - 4) * level))
                    .padding(2)
                if state.charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: height * 0.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: width, height: height)
            Capsule().fill(.white.opacity(0.35)).frame(width: 3, height: height * 0.4)
        }
        .shadow(color: state.batteryColor.opacity(0.4), radius: 6)
    }
}

/// Four bars; the ones that are lit take the color of the signal strength.
private struct SignalBars: View {
    let sim: TwinLineAttributes.SimSignal
    var height: CGFloat = 14

    private var color: Color {
        if !sim.inService { return alertRed }
        switch sim.level {
        case ...1: return warnOrange
        default: return callGreen
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: height * 0.14) {
            ForEach(0..<4, id: \.self) { index in
                let lit = sim.inService && index < sim.level
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(lit ? color : Color.white.opacity(0.2))
                    .frame(width: height * 0.2, height: height * (0.35 + 0.22 * CGFloat(index)))
            }
        }
        .frame(height: height, alignment: .bottom)
        .overlay(alignment: .topTrailing) {
            if !sim.inService {
                Image(systemName: "xmark")
                    .font(.system(size: height * 0.4, weight: .black))
                    .foregroundStyle(alertRed)
                    .offset(x: height * 0.3, y: -height * 0.1)
            }
        }
    }
}

private struct SimChip: View {
    let sim: TwinLineAttributes.SimSignal
    var showCarrier = true
    var big = false

    var body: some View {
        HStack(spacing: big ? 10 : 6) {
            Text("\(sim.slot + 1)")
                .font(.system(size: big ? 15 : 11, weight: .heavy, design: .rounded))
                .foregroundStyle(.black.opacity(0.75))
                .frame(width: big ? 26 : 18, height: big ? 26 : 18)
                .background(teal.gradient, in: Circle())
            SignalBars(sim: sim, height: big ? 24 : 14)
            if showCarrier || !sim.inService {
                Text(sim.inService ? (sim.carrier.isEmpty ? " " : sim.carrier) : String(localized: "No service"))
                    .font(big ? .subheadline.weight(.medium) : .caption2)
                    .foregroundStyle(sim.inService ? Color.secondary : alertRed)
                    .lineLimit(1)
            }
        }
    }
}

private struct CallTimer: View {
    let start: Date
    var color: Color = callGreen

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .frame(width: 58)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
    }
}

private struct CallBadge: View {
    let state: TwinLineAttributes.ContentState
    var size: CGFloat = 34

    var body: some View {
        let ringing = state.callState == "ringing"
        Image(systemName: ringing ? "phone.arrow.down.left.fill" : "phone.fill")
            .font(.system(size: size * 0.46, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(callGreen.gradient, in: Circle())
            .shadow(color: callGreen.opacity(0.6), radius: 8)
            .symbolEffect(.pulse, isActive: ringing)
    }
}

private struct CodeChip: View {
    let code: String
    var size: Font.TextStyle = .title2

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .foregroundStyle(violet)
            Text(code)
                .font(.system(size, design: .monospaced).weight(.heavy))
                .kerning(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(violet.opacity(0.20), in: Capsule())
        .overlay(Capsule().strokeBorder(violet.opacity(0.5), lineWidth: 1))
    }
}

// MARK: Lock Screen

private struct LockScreenView: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if state.showBattery, state.battery != nil || !state.linked {
                    BatteryRing(state: state, size: 40, showsValue: true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    if state.showDevice {
                        Text(state.device).font(.headline).lineLimit(1)
                    }
                    state.detail
                        .font(.caption)
                        .foregroundStyle(state.linked ? Color.secondary : warnOrange)
                }
                Spacer()
                if state.showSignal {
                    VStack(alignment: .trailing, spacing: 6) {
                        ForEach(state.sims, id: \.slot) { SimChip(sim: $0, showCarrier: state.showCarrier) }
                    }
                }
            }
            if state.inCall {
                HStack(spacing: 12) {
                    CallBadge(state: state)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.headline).font(.title3.weight(.semibold)).lineLimit(1)
                        state.detail.font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if state.callState == "active", let start = state.callStart { CallTimer(start: start) }
                }
            } else if let code = state.code {
                HStack {
                    CodeChip(code: code)
                    Text(verbatim: state.codeFrom ?? "")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                }
            }
        }
        .padding(16)
        .animation(.smooth, value: state)
    }
}

// MARK: Dynamic Island

private struct CompactLeading: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        if state.inCall {
            Image(systemName: "phone.fill").foregroundStyle(callGreen)
                .symbolEffect(.pulse, isActive: state.callState == "ringing")
        } else if state.showsCode {
            Image(systemName: "key.fill").foregroundStyle(violet)
        } else if state.showBattery, state.battery != nil || !state.linked {
            BatteryRing(state: state, size: 20)
        } else {
            Image(systemName: state.linked ? "link" : "bolt.slash.fill").foregroundStyle(state.tint)
        }
    }
}

private struct CompactTrailing: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        if state.callState == "active", let start = state.callStart {
            CallTimer(start: start).font(.caption)
        } else if state.callState == "ringing" {
            Text("Incoming").font(.caption2.weight(.bold)).foregroundStyle(callGreen)
        } else if let code = state.code {
            Text(code).font(.system(.caption, design: .monospaced).weight(.heavy)).foregroundStyle(violet)
        } else if state.showSignal, !state.sims.isEmpty {
            HStack(spacing: 5) {
                ForEach(state.sims.prefix(2), id: \.slot) { SignalBars(sim: $0, height: 12) }
            }
        } else if state.showBattery, let battery = state.battery {
            Text("\(battery)%")
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundStyle(state.batteryColor)
        }
    }
}

private struct MinimalView: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        if state.inCall {
            Image(systemName: "phone.fill").foregroundStyle(callGreen)
        } else if state.showsCode {
            Image(systemName: "key.fill").foregroundStyle(violet)
        } else if state.showBattery, state.battery != nil {
            BatteryRing(state: state, size: 18)
        } else {
            Image(systemName: "link").foregroundStyle(state.tint)
        }
    }
}

/// The part below the notch when the island is opened. With a single option switched on it
/// becomes one large, centered element instead of a row of small ones.
private struct ExpandedBody: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        if state.inCall {
            HStack(spacing: 12) {
                CallBadge(state: state, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.headline).font(.title3.weight(.bold)).lineLimit(1)
                    state.detail.font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if state.callState == "active", let start = state.callStart {
                    CallTimer(start: start).font(.title3)
                }
            }
        } else if let code = state.code {
            VStack(spacing: 6) {
                CodeChip(code: code, size: .largeTitle)
                Text(verbatim: state.codeFrom ?? "").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        } else if state.plainCount == 1 {
            single
        } else {
            row
        }
    }

    @ViewBuilder
    private var single: some View {
        if state.showBattery, state.battery != nil {
            VStack(spacing: 8) {
                HStack(spacing: 14) {
                    BatteryPill(state: state, width: 84)
                    Text("\(state.battery ?? 0)%")
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(state.batteryColor)
                        .contentTransition(.numericText())
                }
                Text(state.charging ? "Charging" : "Android battery")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        } else if state.showSignal {
            VStack(spacing: 8) {
                ForEach(state.sims, id: \.slot) { SimChip(sim: $0, showCarrier: state.showCarrier, big: true) }
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 4) {
                Image(systemName: state.linked ? "iphone.and.arrow.forward" : "bolt.slash.fill")
                    .font(.title2).foregroundStyle(state.tint)
                Text(state.device).font(.title3.weight(.bold)).lineLimit(1)
                state.detail.font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var row: some View {
        HStack(spacing: 14) {
            if state.showBattery, state.battery != nil || !state.linked {
                HStack(spacing: 8) {
                    BatteryRing(state: state, size: 34, showsValue: true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(state.charging ? "Charging" : "Battery").font(.caption2).foregroundStyle(.secondary)
                        if let battery = state.battery {
                            Text("\(battery)%")
                                .font(.system(.subheadline, design: .rounded).weight(.bold))
                                .foregroundStyle(state.batteryColor)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if state.showSignal {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(state.sims, id: \.slot) { SimChip(sim: $0, showCarrier: state.showCarrier) }
                }
            }
        }
    }
}

struct TwinLineLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TwinLineAttributes.self) { context in
            LockScreenView(state: context.state)
                .activityBackgroundTint(context.state.tint.opacity(0.22))
                .activitySystemActionForegroundColor(context.state.tint)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 5) {
                        Image(systemName: state.linked ? "link" : "bolt.slash.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(state.tint)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if state.showDevice {
                        Text(state.device)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(state.tint)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedBody(state: state)
                        .padding(.top, 4)
                }
            } compactLeading: {
                CompactLeading(state: state)
            } compactTrailing: {
                CompactTrailing(state: state)
            } minimal: {
                MinimalView(state: state)
            }
            .keylineTint(state.tint)
        }
    }
}
