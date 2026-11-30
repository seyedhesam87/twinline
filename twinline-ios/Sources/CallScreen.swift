import SwiftUI

/// Full-screen call view. iOS only draws its own call screen for incoming calls, so outgoing
/// and active calls get this one.
struct CallScreen: View {
    @Environment(AppModel.self) private var model
    @State private var breathe = false
    @State private var wave = false
    @State private var tapped = 0

    var body: some View {
        let call = model.callInfo
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.28, blue: 0.27), Color(red: 0.02, green: 0.08, blue: 0.1)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            // Slow moving colour so the call screen does not look flat.
            RadialGradient(
                colors: [AppTheme.shared.accent.opacity(0.45), .clear],
                center: wave ? UnitPoint(x: 0.25, y: 0.2) : UnitPoint(x: 0.8, y: 0.35),
                startRadius: 20,
                endRadius: 420
            )
            .ignoresSafeArea()
            .onAppear {
                guard AppTheme.shared.livingAnimations else { return }
                withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { wave = true }
            }

            VStack(spacing: 14) {
                Spacer()
                ZStack {
                    if call?.state == "ringing" {
                        Circle()
                            .stroke(.white.opacity(0.25), lineWidth: 2)
                            .frame(width: 150, height: 150)
                            .scaleEffect(breathe ? 1.25 : 0.9)
                            .opacity(breathe ? 0 : 0.8)
                        Circle()
                            .stroke(.white.opacity(0.16), lineWidth: 2)
                            .frame(width: 150, height: 150)
                            .scaleEffect(breathe ? 1.6 : 1)
                            .opacity(breathe ? 0 : 0.5)
                    }
                    Circle()
                        .fill(.white.opacity(0.14))
                        .frame(width: 120, height: 120)
                        .overlay(
                            Text(initial(call?.title ?? ""))
                                .font(.system(size: 52, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                        )
                        .scaleEffect(call?.state == "active" ? 1 : 1.04)
                        .animation(.easeInOut(duration: 1).repeatForever(autoreverses: true), value: call?.state)
                }
                .onAppear {
                    withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { breathe = true }
                }
                Text(call?.title ?? "")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                status(call)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()

                HStack(spacing: 56) {
                    if call?.state == "ringing" {
                        roundButton("phone.down.fill", .red, "Decline") { model.endCall() }
                        roundButton("phone.fill", .green, "Answer") { model.answerCall() }
                    } else {
                        roundButton("phone.down.fill", .red, "End") { model.endCall() }
                    }
                }
                .padding(.bottom, 48)
            }
            .padding(.horizontal, 24)
        }
        .animation(.smooth, value: call?.state)
    }

    @ViewBuilder
    private func status(_ call: CallInfo?) -> some View {
        switch call?.state ?? "" {
        case "active":
            if let since = call?.since {
                Text(timerInterval: since...Date.distantFuture, countsDown: false).monospacedDigit()
            } else {
                Text("On a call")
            }
        case "ringing":
            Text("Incoming call")
        default:
            Text("Calling…")
        }
    }

    private func roundButton(_ symbol: String, _ color: Color, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Button {
                AppTheme.shared.tap(.medium)
                tapped += 1
                action()
            } label: {
                Image(systemName: symbol)
                    .font(.title)
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(color.gradient, in: Circle())
            }
            .buttonStyle(KeyPressStyle())
            .sensoryFeedback(.impact(weight: .medium), trigger: tapped)
            Text(label).font(.footnote).foregroundStyle(.white.opacity(0.8))
        }
    }

    private func initial(_ text: String) -> String {
        guard let first = text.first(where: { $0.isLetter || $0.isNumber }) else { return "•" }
        return String(first).uppercased()
    }
}
