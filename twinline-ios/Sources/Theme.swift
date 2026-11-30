import SwiftUI
import LocalAuthentication
import UIKit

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
        var second: Color { color.lightened(0.22) }
    }

    /// The same accent colors as the Android app, plus two new ones.
    static let accents: [Accent] = [
        Accent(id: "teal", color: Color(red: 0.06, green: 0.46, blue: 0.43)),
        Accent(id: "sky", color: Color(red: 0.05, green: 0.65, blue: 0.91)),
        Accent(id: "indigo", color: Color(red: 0.39, green: 0.40, blue: 0.95)),
        Accent(id: "violet", color: Color(red: 0.55, green: 0.36, blue: 0.96)),
        Accent(id: "pink", color: Color(red: 0.93, green: 0.28, blue: 0.60)),
        Accent(id: "amber", color: Color(red: 0.96, green: 0.62, blue: 0.04)),
        Accent(id: "orange", color: Color(red: 0.98, green: 0.45, blue: 0.09)),
        Accent(id: "green", color: Color(red: 0.13, green: 0.77, blue: 0.37)),
        Accent(id: "mint", color: Color(red: 0.00, green: 0.78, blue: 0.75)),
        Accent(id: "crimson", color: Color(red: 0.90, green: 0.20, blue: 0.32)),
    ]

    /// How round the cards and bubbles are.
    enum Radius: String, CaseIterable, Identifiable {
        case soft, round, pill
        var id: String { rawValue }
        var value: CGFloat {
            switch self {
            case .soft: return 16
            case .round: return 22
            case .pill: return 30
            }
        }
        var title: LocalizedStringKey {
            switch self {
            case .soft: return "Soft"
            case .round: return "Round"
            case .pill: return "Pill"
            }
        }
    }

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
    /// Aurora background instead of the plain tinted one.
    var auroraBackground: Bool { didSet { defaults.set(auroraBackground, forKey: "auroraBackground") } }
    /// The island and the app breathe with a soft animation.
    var livingAnimations: Bool { didSet { defaults.set(livingAnimations, forKey: "livingAnimations") } }
    /// Haptic feedback all over the app.
    var haptics: Bool { didSet { defaults.set(haptics, forKey: "haptics") } }
    /// Larger, floating tab bar.
    var floatingTabBar: Bool { didSet { defaults.set(floatingTabBar, forKey: "floatingTabBar") } }
    var cornerStyle: Radius { didSet { defaults.set(cornerStyle.rawValue, forKey: "cornerStyle") } }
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
    var accentSecond: Color { Self.accents.first { $0.id == accentID }?.second ?? Self.accents[0].second }
    var corner: CGFloat { cornerStyle.value }

    /// The accent as a soft two-colour gradient, used on filled buttons and bubbles.
    var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentSecond], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private init() {
        mode = Mode(rawValue: defaults.string(forKey: "themeMode") ?? "") ?? .system
        accentID = defaults.string(forKey: "themeAccent") ?? "teal"
        pureBlack = defaults.bool(forKey: "themeBlack")
        hidePreviews = defaults.bool(forKey: "hidePreviews")
        autoCopyCode = defaults.bool(forKey: "autoCopyCode")
        colorfulAvatars = defaults.object(forKey: "colorfulAvatars") as? Bool ?? true
        textSize = defaults.object(forKey: "textSize") as? Int ?? 1
        showDayChips = defaults.object(forKey: "showDayChips") as? Bool ?? true
        auroraBackground = defaults.object(forKey: "auroraBackground") as? Bool ?? true
        livingAnimations = defaults.object(forKey: "livingAnimations") as? Bool ?? true
        haptics = defaults.object(forKey: "haptics") as? Bool ?? true
        floatingTabBar = defaults.object(forKey: "floatingTabBar") as? Bool ?? true
        cornerStyle = Radius(rawValue: defaults.string(forKey: "cornerStyle") ?? "") ?? .round
        appLock = defaults.bool(forKey: "appLock")
        locked = defaults.bool(forKey: "appLock")
    }

    // MARK: Haptics

    func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard haptics else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    func success() {
        guard haptics else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func warning() {
        guard haptics else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    func selection() {
        guard haptics else { return }
        UISelectionFeedbackGenerator().selectionChanged()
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
                if ok {
                    withAnimation(.smooth) { self.locked = false }
                    self.success()
                }
            }
        }
    }
}

/// A soft background: a base colour plus slowly drifting colour blobs (the aurora),
/// or the simple tinted gradient when the aurora is turned off.
struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme
    @State private var drift = false

    var body: some View {
        let theme = AppTheme.shared
        let dark = scheme == .dark
        ZStack {
            base(dark: dark, theme: theme)
            if theme.auroraBackground {
                // A slow, living gradient behind everything.
                RadialGradient(
                    colors: [theme.accent.opacity(dark ? 0.34 : 0.24), .clear],
                    center: drift ? UnitPoint(x: 0.22, y: 0.14) : UnitPoint(x: 0.82, y: 0.30),
                    startRadius: 10,
                    endRadius: 420
                )
                .blendMode(dark ? .plusLighter : .normal)
                RadialGradient(
                    colors: [theme.accentSecond.opacity(dark ? 0.26 : 0.18), .clear],
                    center: drift ? UnitPoint(x: 0.80, y: 0.72) : UnitPoint(x: 0.18, y: 0.84),
                    startRadius: 10,
                    endRadius: 380
                )
                .blendMode(dark ? .plusLighter : .normal)
                .opacity(theme.livingAnimations ? 1 : 0.7)
            } else {
                LinearGradient(
                    colors: [theme.accent.opacity(dark ? 0.22 : 0.16), .clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
            // A faint dotted grain so flat areas do not look empty.
            GrainOverlay(opacity: dark ? 0.05 : 0.035)
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.5), value: theme.accentID)
        .animation(.smooth(duration: 0.5), value: theme.pureBlack)
        .animation(.smooth(duration: 0.5), value: theme.auroraBackground)
        .onAppear {
            guard theme.livingAnimations else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { drift = true }
        }
    }

    @ViewBuilder
    private func base(dark: Bool, theme: AppTheme) -> some View {
        if dark {
            (theme.pureBlack ? Color.black : Color(red: 0.045, green: 0.065, blue: 0.062))
        } else {
            Color(red: 0.957, green: 0.984, blue: 0.976)
        }
    }
}

/// Very light noise made of tiny dots, drawn once.
private struct GrainOverlay: View {
    let opacity: Double

    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 7
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : step / 2
                while x < size.width {
                    let rect = CGRect(x: x, y: y, width: 1.1, height: 1.1)
                    context.fill(Path(ellipseIn: rect), with: .color(.primary.opacity(0.5)))
                    x += step
                }
                y += step
                row += 1
            }
        }
        .opacity(opacity)
        .allowsHitTesting(false)
    }
}

extension Color {
    /// A lighter or darker copy of the colour, without needing iOS 18's `mix`.
    func lightened(_ amount: Double) -> Color {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return self }
        let target: CGFloat = amount >= 0 ? 1 : 0
        let t = CGFloat(abs(amount))
        return Color(
            red: Double(r + (target - r) * t),
            green: Double(g + (target - g) * t),
            blue: Double(b + (target - b) * t),
            opacity: Double(a)
        )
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
        Color(red: 0.00, green: 0.78, blue: 0.75),
        Color(red: 0.90, green: 0.20, blue: 0.32),
    ]

    static func color(for text: String) -> Color {
        let sum = text.unicodeScalars.reduce(0) { ($0 &+ Int($1.value)) % 9973 }
        return colors[sum % colors.count]
    }

    static func colors(for text: String) -> [Color] {
        let base = color(for: text)
        return [base.lightened(0.18), base.lightened(-0.12)]
    }
}

/// Round avatar with the first letter of a name, on a soft gradient, with an
/// optional ring for a running call and an unread badge.
struct Avatar: View {
    let text: String
    var size: CGFloat = 44
    var ring: Color?
    var unread: Int = 0

    var body: some View {
        let theme = AppTheme.shared
        let colors = theme.colorfulAvatars
            ? AvatarPalette.colors(for: text)
            : [theme.accent, theme.accentSecond]
        ZStack(alignment: .topTrailing) {
            Text(initial)
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: Circle()
                )
                .overlay(Circle().strokeBorder(.white.opacity(0.30), lineWidth: 1))
                .overlay {
                    if let ring {
                        Circle().strokeBorder(ring.opacity(0.9), lineWidth: 2.5)
                            .scaleEffect(1.12)
                    }
                }
                .shadow(color: colors[0].opacity(0.35), radius: size * 0.14, y: size * 0.07)

            if unread > 0 {
                Text(unread > 99 ? "99+" : "\(unread)")
                    .font(.system(size: max(9, size * 0.24), weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, size * 0.10)
                    .frame(minWidth: size * 0.30, minHeight: size * 0.30)
                    .background(Capsule().fill(.red.gradient))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                    .offset(x: size * 0.16, y: -size * 0.06)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.4), value: unread)
    }

    private var initial: String {
        guard let c = text.first(where: { $0.isLetter || $0.isNumber }) else { return "•" }
        return String(c).uppercased()
    }
}

struct LockView: View {
    @State private var breathe = false

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(AppTheme.shared.accent.opacity(0.18))
                        .frame(width: 128, height: 128)
                        .scaleEffect(breathe ? 1.08 : 0.94)
                        .blur(radius: 2)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 40, weight: .medium))
                        .foregroundStyle(AppTheme.shared.accentGradient)
                        .symbolEffect(.pulse.byLayer, options: .repeating, isActive: AppTheme.shared.livingAnimations)
                        .frame(width: 104, height: 104)
                        .liquidGlass(in: Circle())
                }
                Text("TwinLine is locked").font(.title3.weight(.semibold))
                Button("Unlock") {
                    AppTheme.shared.tap(.medium)
                    AppTheme.shared.unlock()
                }
                .buttonStyle(PillButtonStyle())
            }
        }
        .onAppear {
            AppTheme.shared.unlock()
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { breathe = true }
        }
    }
}

/// A big filled pill button in the accent colour.
struct PillButtonStyle: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(filled ? Color.white : AppTheme.shared.accent)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background {
                if filled {
                    Capsule().fill(AppTheme.shared.accentGradient)
                } else {
                    Capsule().fill(AppTheme.shared.accent.opacity(0.14))
                }
            }
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}
