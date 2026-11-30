import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppTheme.self) private var theme

    var body: some View {
        Group {
            if model.pairing == nil {
                PairView()
            } else {
                MainTabs()
            }
        }
        .background { AppBackground() }
        .tint(theme.accent)
        .preferredColorScheme(theme.mode.scheme)
        .overlay {
            if theme.locked || theme.shielded {
                if theme.locked { LockView() } else { AppBackground() }
            }
        }
        .animation(.smooth, value: theme.locked)
        .animation(.smooth(duration: 0.4), value: model.pairing == nil)
        .alert("Something went wrong", isPresented: errorShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            MessagesView()
                .tabItem { Label("Messages", systemImage: "message") }
            CallsView()
                .tabItem { Label("Calls", systemImage: "phone") }
            ContactsView()
                .tabItem { Label("Contacts", systemImage: "person.2") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            StatusStrip()
        }
        .sensoryFeedback(.success, trigger: model.link == .linked)
        .fullScreenCover(isPresented: Binding(get: { model.callInfo != nil && !model.callMinimized }, set: { _ in })) {
            CallScreen()
        }
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
}

/// A thin banner that only appears while the other phone cannot be reached.
struct StatusStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            if model.callInfo != nil, model.callMinimized {
                Button {
                    withAnimation(.smooth) { model.callMinimized = false }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "phone.fill").symbolEffect(.pulse)
                        Text(model.callInfo?.title ?? "")
                            .lineLimit(1)
                        if let since = model.callInfo?.since {
                            Text(timerInterval: since...Date.distantFuture, countsDown: false).monospacedDigit()
                        }
                        Spacer()
                        Text("Return to call").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color.green.gradient, in: Capsule())
                    .padding(.horizontal, 12)
                }
                .buttonStyle(KeyPressStyle())
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let text = message {
                HStack(spacing: 6) {
                    Image(systemName: model.link == .connecting ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                        .symbolEffect(.variableColor.iterative, isActive: model.link == .connecting || model.link == .scanning)
                    Text(text)
                        .multilineTextAlignment(.center)
                }
                .font(.footnote)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .padding(.horizontal, 12)
                .liquidGlass(in: Capsule())
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: message == nil)
        .animation(.spring(duration: 0.45, bounce: 0.2), value: model.callMinimized)
    }

    private var message: LocalizedStringKey? {
        switch model.link {
        case .linked:
            return nil
        case .bluetoothOff:
            return "Bluetooth is off. Turn it on to reach the other phone."
        case .unauthorized:
            return "Allow Bluetooth for TwinLine in iOS Settings."
        case .connecting:
            return "Connecting to the other phone…"
        case .idle, .scanning:
            return "The other phone is out of reach."
        }
    }
}
