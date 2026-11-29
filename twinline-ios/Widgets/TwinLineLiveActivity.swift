import ActivityKit
import WidgetKit
import SwiftUI

private let accent = Color(red: 0.06, green: 0.46, blue: 0.43)

private extension TwinLineAttributes.ContentState {
    var inCall: Bool { callState != nil }

    var symbol: String {
        switch callState ?? "" {
        case "ringing":
            return "phone.arrow.down.left"
        case "active":
            return "phone.fill"
        default:
            if !linked { return "antenna.radiowaves.left.and.right.slash" }
            return code == nil ? "link" : "key.fill"
        }
    }

    /// The big line: who is calling, the code, or the phone's name.
    var headline: String {
        if inCall {
            let title = callTitle ?? ""
            return title.isEmpty ? "-" : title
        }
        if let code { return code }
        return device
    }

    var showsCode: Bool { !inCall && code != nil }

    var detail: Text {
        switch callState ?? "" {
        case "ringing":
            return Text("Incoming call")
        case "active":
            return Text("On a call")
        default:
            if !linked { return Text("Out of reach") }
            if code != nil { return Text(verbatim: codeFrom ?? "") }
            return Text("Linked")
        }
    }

    var headlineFont: Font {
        showsCode ? Font.system(.title2, design: .monospaced).bold() : Font.headline
    }
}

private struct CallTimer: View {
    let start: Date

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .frame(width: 64, alignment: .trailing)
    }
}

private struct LockScreenView: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: state.symbol)
                .font(.title2)
                .foregroundStyle(accent)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.headline)
                    .font(state.headlineFont)
                    .lineLimit(1)
                state.detail
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if state.callState == "active", let start = state.callStart {
                CallTimer(start: start)
            }
        }
        .padding()
    }
}

private struct CompactTrailing: View {
    let state: TwinLineAttributes.ContentState

    var body: some View {
        if state.callState == "active", let start = state.callStart {
            CallTimer(start: start)
                .font(.caption)
                .frame(width: 48)
        } else if state.callState == "ringing" {
            Image(systemName: "bell.fill")
                .foregroundStyle(accent)
        } else if let code = state.code {
            Text(code)
                .font(Font.system(.caption, design: .monospaced).bold())
        }
    }
}

struct TwinLineLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TwinLineAttributes.self) { context in
            LockScreenView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.symbol)
                        .font(.title2)
                        .foregroundStyle(accent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.callState == "active", let start = context.state.callStart {
                        CallTimer(start: start)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.headline)
                        .font(context.state.headlineFont)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    context.state.detail
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol)
                    .foregroundStyle(accent)
            } compactTrailing: {
                CompactTrailing(state: context.state)
            } minimal: {
                Image(systemName: context.state.symbol)
                    .foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}
