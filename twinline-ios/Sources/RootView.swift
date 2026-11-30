import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppTheme.self) private var theme

    var body: some View {
        Group {
            if model.pairing == nil {
                PairView()
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                MainTabs()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            }
        }
        .background { AppBackground() }
        .tint(theme.accent)
        .preferredColorScheme(theme.mode.scheme)
        .overlay {
            if theme.locked || theme.shielded {
                if theme.locked {
                    LockView()
                        .transition(.opacity)
                } else {
                    AppBackground()
                }
            }
        }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastView(text: toast)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.smooth, value: theme.locked)
        .animation(.smooth(duration: 0.4), value: model.pairing == nil)
        .animation(.spring(duration: 0.4, bounce: 0.3), value: model.toast)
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

/// A small floating message at the top, for "code copied" and the like.
struct ToastView: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(text)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .liquidGlass(in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(AppTheme.self) private var theme
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            MessagesView()
                .tabItem { Label("Messages", systemImage: "message.fill") }
                .tag(0)
                .badge(model.unreadTotal)
            CallsView()
                .tabItem { Label("Calls", systemImage: "phone.fill") }
                .tag(1)
            ContactsView()
                .tabItem { Label("Contacts", systemImage: "person.2.fill") }
                .tag(2)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(3)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            StatusStrip()
        }
        .sensoryFeedback(trigger: model.link == .linked) { _, linked in
            linked ? .impact(weight: .medium) : .warning
        }
        .sensoryFeedback(trigger: selection) { _, _ in .selection }
        .fullScreenCover(isPresented: Binding(get: { model.callInfo != nil }, set: { _ in })) {
            CallScreen()
        }
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
}

/// A thin banner that only appears while the other phone cannot be reached,
/// with a pulsing dot and a retry button.
struct StatusStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if let text = message {
                HStack(spacing: 8) {
                    PulseDot(color: model.link == .connecting || model.link == .scanning ? .orange : .red)
                    Image(systemName: icon)
                        .symbolEffect(.variableColor.iterative, isActive: model.link == .connecting || model.link == .scanning)
                    Text(text)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if model.link != .unauthorized && model.link != .bluetoothOff {
                        Button {
                            model.refreshNow()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.shared.accent)
                    }
                }
                .font(.footnote)
                .padding(.vertical, 7)
                .padding(.horizontal, 12)
                .liquidGlass(in: Capsule())
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: message == nil)
    }

    private var icon: String {
        switch model.link {
        case .connecting: return "antenna.radiowaves.left.and.right"
        case .bluetoothOff: return "bolt.slash"
        case .unauthorized: return "lock.slash"
        default: return "antenna.radiowaves.left.and.right.slash"
        }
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

/// Puts the unread count on the Messages tab, and leaves it off when there is nothing new.
private struct UnreadBadge: ViewModifier {
    let count: Int

    func body(content: Content) -> some View {
        if count > 0 {
            content.badge(count)
        } else {
            content
        }
    }
}
