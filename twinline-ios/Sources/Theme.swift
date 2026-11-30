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
    var colorfulAvatars: Bool { didSet { defaults.set(colorfulAvatars, forKey: "colorfulAvatars") } }
    /// 0 small, 1 normal, 2 large.
    var textSize: Int { didSet { defaults.set(textSize, forKey: "textSize") } }
    var showDayChips: Bool { didSet { defaults.set(showDayChips, forKey: "showDayChips") } }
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

    var bubbleFont: Font {
        switch textSize {
        case 0: return .subheadline
        case 2: return .title3
        default: return .body
        }
    }

    var accent: Color { Self.accents.first { $0.id == accentID }?.color ?? Self.accents[0].color }

    private init() {
        mode = Mode(rawValue: defaults.string(forKey: "themeMode") ?? "") ?? .system
        accentID = defaults.string(forKey: "themeAccent") ?? "teal"
        pureBlack = defaults.bool(forKey: "themeBlack")
        hidePreviews = defaults.bool(forKey: "hidePreviews")
        autoCopyCode = defaults.bool(forKey: "autoCopyCode")
        colorfulAvatars = defaults.object(forKey: "colorfulAvatars") as? Bool ?? true
        textSize = defaults.object(forKey: "textSize") as? Int ?? 1
        showDayChips = defaults.object(forKey: "showDayChips") as? Bool ?? true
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
            Circle()
                .fill(theme.accent.opacity(scheme == .dark ? 0.16 : 0.10))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: 150, y: 330)
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.4), value: theme.accentID)
        .animation(.smooth(duration: 0.4), value: theme.pureBlack)
    }
}

/// Colors for the contact avatars, picked from the name so each person keeps theirs.
enum AvatarPalette {
    static let colors: [Color] = [
        Color(red: 0.05, green: 0.65, blue: 0.91),
        Color(red: 0.39, green: 0.40, blue: 0.95),
        Color(red: 0.55, green: 0.36, blue: 0.96),
        Color(red: 0.93, green: 0.28, blue: 0.60),
        Color(red: 0.98, green: 0.45, blue: 0.09),
        Color(red: 0.96, green: 0.62, blue: 0.04),
        Color(red: 0.13, green: 0.77, blue: 0.37),
        Color(red: 0.06, green: 0.46, blue: 0.43),
    ]

    static func color(for text: String) -> Color {
        let sum = text.unicodeScalars.reduce(0) { ($0 &+ Int($1.value)) % 9973 }
        return colors[sum % colors.count]
    }
}

/// Round avatar with the first letter of a name, on a soft gradient.
struct Avatar: View {
    let text: String
    var size: CGFloat = 44

    var body: some View {
        let theme = AppTheme.shared
        let base = theme.colorfulAvatars ? AvatarPalette.color(for: text) : theme.accent
        Text(initial)
            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [base, base.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Circle()
            )
            .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1))
            .shadow(color: base.opacity(0.30), radius: size * 0.12, y: size * 0.06)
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
