import Foundation

/// Time for today, date for older items.
func shortDate(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) {
        return date.formatted(date: .omitted, time: .shortened)
    }
    return date.formatted(date: .abbreviated, time: .omitted)
}

/// Time with seconds, for the link journal.
func preciseTime(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) {
        return date.formatted(date: .omitted, time: .standard)
    }
    return date.formatted(date: .abbreviated, time: .shortened)
}

/// "Today", "Yesterday" or a full day name, used for section headers.
func dayTitle(_ date: Date) -> String {
    let cal = Calendar.current
    if cal.isDateInToday(date) { return String(localized: "Today") }
    if cal.isDateInYesterday(date) { return String(localized: "Yesterday") }
    return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
}

/// "just now", "4 min ago", "2 h ago" or a date.
func relative(_ date: Date) -> String {
    let seconds = Date().timeIntervalSince(date)
    if seconds < 45 { return String(localized: "just now") }
    if seconds < 3600 { return String(format: String(localized: "%lld min ago"), Int(seconds / 60)) }
    if seconds < 86_400 { return String(format: String(localized: "%lld h ago"), Int(seconds / 3600)) }
    return shortDate(date)
}

/// 0:07, 4:31, 1:02:09 for call durations.
func duration(_ seconds: Int) -> String {
    let s = max(0, seconds)
    let h = s / 3600
    let m = (s % 3600) / 60
    let sec = s % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
    return String(format: "%d:%02d", m, sec)
}

/// Size of the local store, for Settings.
func byteCount(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
