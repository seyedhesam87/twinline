import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.pairing == nil {
                PairView()
            } else {
                MainTabs()
            }
        }
        .tint(Color(red: 0.06, green: 0.46, blue: 0.43))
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
        .fullScreenCover(isPresented: Binding(get: { model.callInfo != nil }, set: { _ in })) {
            CallScreen()
        }
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
}

/// A thin banner that only appears while the other phone cannot be reached.
struct StatusStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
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
