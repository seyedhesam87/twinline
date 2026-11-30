import SwiftUI

extension View {
    /// A rounded glass card used for list rows.
    func rowCard(cornerRadius: CGFloat = 22) -> some View {
        self
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Friendly empty state with a big glass icon.
struct EmptyState: View {
    let icon: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(AppTheme.shared.accent)
                .frame(width: 104, height: 104)
                .liquidGlass(in: Circle())
            Text(title).font(.title3.weight(.semibold))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }
}

/// Small round action button (call, message).
struct RoundAction: View {
    let icon: String
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(filled ? Color.white : AppTheme.shared.accent)
                .frame(width: 40, height: 40)
                .background {
                    if filled {
                        Circle().fill(AppTheme.shared.accent.gradient)
                    } else {
                        Circle().fill(AppTheme.shared.accent.opacity(0.14))
                    }
                }
        }
        .buttonStyle(KeyPressStyle())
    }
}

/// Title above a group of cards.
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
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
