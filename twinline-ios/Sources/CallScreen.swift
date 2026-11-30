import SwiftUI

/// Full-screen call view. iOS only draws its own call screen for incoming calls, so outgoing
/// and active calls get this one.
struct CallScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let call = model.callInfo
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.28, blue: 0.27), Color(red: 0.02, green: 0.08, blue: 0.1)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 14) {
                HStack {
                    Button {
                        withAnimation(.smooth) { model.callMinimized = true }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .liquidGlass(in: Circle(), interactive: true)
                    }
                    Spacer()
                }
                .padding(.top, 8)
                Spacer()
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
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.title)
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(color.gradient, in: Circle())
            }
            .buttonStyle(KeyPressStyle())
            Text(label).font(.footnote).foregroundStyle(.white.opacity(0.8))
        }
    }

    private func initial(_ text: String) -> String {
        guard let first = text.first(where: { $0.isLetter || $0.isNumber }) else { return "•" }
        return String(first).uppercased()
    }
}
