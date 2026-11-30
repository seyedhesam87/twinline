import Foundation

/// Time for today, date for older items.
func shortDate(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) {
        return date.formatted(date: .omitted, time: .shortened)
    }
    return date.formatted(date: .abbreviated, time: .omitted)
}

/// "Today", "Yesterday" or a full day name, used for section headers.
func dayTitle(_ date: Date) -> String {
    let cal = Calendar.current
    if cal.isDateInToday(date) { return String(localized: "Today") }
    if cal.isDateInYesterday(date) { return String(localized: "Yesterday") }
    return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
}
