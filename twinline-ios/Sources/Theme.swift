import SwiftUI
import LocalAuthentication

/// Look and privacy options, mirroring the Android app's colors.
@Observable
final class AppTheme {
    static let shared = AppTheme()

    enum Mode: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var scheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .light: return .light
            case .dark: return .dark
            }
        }
        var title: LocalizedStringKey {
            switch self {
            case .system: return "System"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
    }

    struct Accent: Identifiable {
        let id: String
        let color: Color
    }

    /// The same accent colors as the Android app.
    static let accents: [Accent] = [
        Accent(id: "teal", color: Color(red: 0.06, green: 0.46, blue: 0.43)),
        Accent(id: "sky", color: Color(red: 0.05, green: 0.65, blue: 0.91)),
        Accent(id: "indigo", color: Color(red: 0.39, green: 0.40, blue: 0.95)),
        Accent(id: "violet", color: Color(red: 0.55, green: 0.36, blue: 0.96)),
        Accent(id: "pink", color: Color(red: 0.93, green: 0.28, blue: 0.60)),
        Accent(id: "amber", color: Color(red: 0.96, green: 0.62, blue: 0.04)),
        Accent(id: "orange", color: Color(red: 0.98, green: 0.45, blue: 0.09)),
        Accent(id: "green", color: Color(red: 0.13, green: 0.77, blue: 0.37)),
    ]

    private let defaults = UserDefaults.standard

    var mode: Mode { didSet { defaults.set(mode.rawValue, forKey: "themeMode") } }
    var accentID: String { didSet { defaults.set(accentID, forKey: "themeAccent") } }
    var pureBlack: Bool { didSet { defaults.set(pureBlack, forKey: "themeBlack") } }
    var hidePreviews: Bool { didSet { defaults.set(hidePreviews, forKey: "hidePreviews") } }
    var autoCopyCode: Bool { didSet { defaults.set(autoCopyCode, forKey: "autoCopyCode") } }
    var appLock: Bool {
        didSet {
            defaults.set(appLock, forKey: "appLock")
            if !appLock { locked = false }
        }
    }

    /// True while the app is waiting for Face ID / passcode.
    var locked = false
    /// Hides the content in the app switcher.
    var shielded = false
    private var authenticating = false

    var accent: Color { Self.accents.first { $0.id == accentID }?.color ?? Self.accents[0].color }

    private init() {
        mode = Mode(rawValue: defaults.string(forKey: "themeMode") ?? "") ?? .system
        accentID = defaults.string(forKey: "themeAccent") ?? "teal"
        pureBlack = defaults.bool(forKey: "themeBlack")
        hidePreviews = defaults.bool(forKey: "hidePreviews")
        autoCopyCode = defaults.bool(forKey: "autoCopyCode")
        appLock = defaults.bool(forKey: "appLock")
        locked = defaults.bool(forKey: "appLock")
    }

    // MARK: Lock

    func appWentToBackground() {
        if appLock { locked = true }
    }

    func unlock() {
        guard locked, !authenticating else { return }
        authenticating = true
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode set: nothing to ask for.
            locked = false
            authenticating = false
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Unlock TwinLine")) { ok, _ in
            DispatchQueue.main.async {
                self.authenticating = false
                if ok { withAnimation(.smooth) { self.locked = false } }
            }
        }
    }
}

/// A soft background tinted with the accent color, or pure black in dark mode when chosen.
struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = AppTheme.shared
        ZStack {
            if scheme == .dark {
                (theme.pureBlack ? Color.black : Color(red: 0.055, green: 0.082, blue: 0.078))
            } else {
                Color(red: 0.957, green: 0.984, blue: 0.976)
            }
            LinearGradient(
                colors: [theme.accent.opacity(scheme == .dark ? 0.22 : 0.16), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.4), value: theme.accentID)
        .animation(.smooth(duration: 0.4), value: theme.pureBlack)
    }
}

/// Round glass avatar with the first letter of a name.
struct Avatar: View {
    let text: String
    var size: CGFloat = 44

    var body: some View {
        Text(initial)
            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
            .foregroundStyle(AppTheme.shared.accent)
            .frame(width: size, height: size)
            .liquidGlass(in: Circle())
    }

    private var initial: String {
        guard let c = text.first(where: { $0.isLetter || $0.isNumber }) else { return "•" }
        return String(c).uppercased()
    }
}

struct LockView: View {
    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(AppTheme.shared.accent)
                    .frame(width: 96, height: 96)
                    .liquidGlass(in: Circle())
                Text("TwinLine is locked").font(.title3.weight(.semibold))
                Button("Unlock") { AppTheme.shared.unlock() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .onAppear { AppTheme.shared.unlock() }
    }
}
