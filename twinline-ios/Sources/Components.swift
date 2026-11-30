import SwiftUI

extension View {
    /// A rounded glass card used for list rows.
    func rowCard(cornerRadius: CGFloat? = nil, tint: Color? = nil) -> some View {
        let radius = cornerRadius ?? AppTheme.shared.corner
        return self
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                shape.fill(.ultraThinMaterial)
                    .overlay {
                        if let tint {
                            shape.fill(tint.opacity(0.10))
                        }
                    }
                    .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1))
                    .shadow(color: .black.opacity(0.07), radius: 12, y: 5)
            }
    }

    /// A gentle press: the row shrinks a little and dims, like a native cell.
    func pressableRow() -> some View {
        .buttonStyle(RowPressStyle())
    }
}

/// Shrink-and-spring feedback for any tappable row.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(.spring(duration: 0.28, bounce: 0.35), value: configuration.isPressed)
    }
}

/// Friendly empty state with a big glass icon that floats.
struct EmptyState: View {
    let icon: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    @State private var float = false

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(AppTheme.shared.accent.opacity(0.16))
                    .frame(width: 132, height: 132)
                    .blur(radius: 18)
                    .scaleEffect(float ? 1.1 : 0.92)
                Image(systemName: icon)
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(AppTheme.shared.accentGradient)
                    .symbolEffect(.pulse.byLayer, options: .repeating, isActive: AppTheme.shared.livingAnimations)
                    .frame(width: 104, height: 104)
                    .liquidGlass(in: Circle())
                    .offset(y: float ? -4 : 4)
            }
            Text(title).font(.title3.weight(.semibold))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
        .onAppear {
            guard AppTheme.shared.livingAnimations else { return }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { float = true }
        }
    }
}

/// Small round action button (call, message).
struct RoundAction: View {
    let icon: String
    var filled = false
    var color: Color?
    let action: () -> Void

    var body: some View {
        Button {
            AppTheme.shared.tap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(filled ? Color.white : (color ?? AppTheme.shared.accent))
                .frame(width: 40, height: 40)
                .background {
                    if filled {
                        Circle().fill((color ?? AppTheme.shared.accent).gradient)
                    } else {
                        Circle().fill((color ?? AppTheme.shared.accent).opacity(0.14))
                    }
                }
                .contentTransition(.opacity)
        }
        .buttonStyle(KeyPressStyle())
    }
}

/// Title above a group of cards.
struct SectionLabel: View {
    let text: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Centered date chip between chat bubbles.
struct DayChip: View {
    let date: Date

    var body: some View {
        Text(dayTitle(date))
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .liquidGlass(in: Capsule())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
    }
}

/// A tiny coloured dot that pulses, used for the link state.
struct PulseDot: View {
    let color: Color
    var active = true
    @State private var on = false

    var body: some View {
        ZStack {
            if active {
                Circle()
                    .fill(color.opacity(0.35))
                    .frame(width: 16, height: 16)
                    .scaleEffect(on ? 1.4 : 0.6)
                    .opacity(on ? 0 : 1)
            }
            Circle().fill(color).frame(width: 8, height: 8)
        }
        .frame(width: 16, height: 16)
        .onAppear {
            guard active else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { on = true }
        }
    }
}

/// A small pill with an icon and text, used for filters and badges.
struct Chip: View {
    let text: String
    var icon: String?
    var selected = false
    var tint: Color?

    var body: some View {
        let color = tint ?? AppTheme.shared.accent
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon).font(.caption2.weight(.bold))
            }
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundStyle(selected ? Color.white : color)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background {
            Capsule()
                .fill(selected ? AnyShapeStyle(color.gradient) : AnyShapeStyle(color.opacity(0.13)))
        }
        .overlay(Capsule().strokeBorder(color.opacity(selected ? 0 : 0.18), lineWidth: 1))
    }
}

/// A thin progress bar in the accent colour, used in the stats sheet.
struct MeterBar: View {
    let value: Double
    var tint: Color = AppTheme.shared.accent
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.15))
                Capsule()
                    .fill(tint.gradient)
                    .frame(width: max(4, proxy.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: height)
    }
}

/// A little hero header with a big number and a caption, used by the stats and the hub.
struct StatTile: View {
    let value: String
    let caption: LocalizedStringKey
    var icon: String
    var tint: Color?

    var body: some View {
        let color = tint ?? AppTheme.shared.accent
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(color.opacity(0.14), in: Circle())
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .contentTransition(.numericText())
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background {
            let shape = RoundedRectangle(cornerRadius: AppTheme.shared.corner, style: .continuous)
            shape.fill(.ultraThinMaterial)
                .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1))
        }
    }
}
