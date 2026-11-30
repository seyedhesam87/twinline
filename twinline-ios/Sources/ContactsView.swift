import SwiftUI

struct ContactsView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var sort = Sort.name

    private enum Sort: String, CaseIterable, Identifiable {
        case name, recent
        var id: String { rawValue }
        var title: LocalizedStringKey { self == .name ? "Name" : "Recent" }
    }

    private var filtered: [Contact] {
        let text = query.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return model.contacts }
        let digits = AppModel.cleanNumber(text)
        return model.contacts.filter { contact in
            contact.name.localizedCaseInsensitiveContains(text)
                || (!digits.isEmpty && contact.nums.contains { AppModel.cleanNumber($0).contains(digits) })
        }
    }

    private func letter(of name: String) -> String {
        guard let c = name.first(where: { $0.isLetter || $0.isNumber }), c.isLetter else { return "#" }
        return String(c).uppercased()
    }

    private struct LetterGroup: Identifiable {
        let key: String
        let items: [Contact]
        var id: String { key }
    }

    private var sections: [LetterGroup] {
        let groups = Dictionary(grouping: filtered) { letter(of: $0.name) }
        let keys = groups.keys.sorted { a, b in
            if a == "#" { return false }
            if b == "#" { return true }
            return a.localizedStandardCompare(b) == .orderedAscending
        }
        return keys.map { LetterGroup(key: $0, items: groups[$0] ?? []) }
    }

    /// The people the user texted or called most in the last week.
    private var frequent: [Contact] {
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        var counts: [String: Int] = [:]
        for sms in model.messages where sms.date > cutoff {
            counts[AppModel.key(for: sms.addr), default: 0] += 1
        }
        for call in model.calls where call.date > cutoff {
            counts[AppModel.key(for: call.number), default: 0] += 1
        }
        let ranked = counts.sorted { $0.value > $1.value }.compactMap { key, _ in
            model.contacts.first { contact in contact.nums.contains { AppModel.key(for: $0) == key } }
        }
        var seen = Set<Int64>()
        return ranked.filter { seen.insert($0.id).inserted }.prefix(6).map { $0 }
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.contacts.isEmpty {
                    EmptyState(
                        icon: "person.2.fill",
                        title: "No contacts yet",
                        text: "Contacts from the other phone show up here after the first sync."
                    )
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10, pinnedViews: [.sectionHeaders]) {
                            if query.isEmpty && sort == .name && !frequent.isEmpty {
                                Section {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 14) {
                                            ForEach(frequent) { contact in
                                                NavigationLink {
                                                    ContactDetail(contact: contact)
                                                } label: {
                                                    VStack(spacing: 5) {
                                                        Avatar(text: contact.name, size: 54)
                                                        Text(contact.name.split(separator: " ").first.map(String.init) ?? contact.name)
                                                            .font(.caption2.weight(.medium))
                                                            .lineLimit(1)
                                                            .frame(width: 62)
                                                    }
                                                }
                                                .buttonStyle(RowPressStyle())
                                            }
                                        }
                                        .padding(.vertical, 4)
                                    }
                                    .scrollClipDisabled()
                                } header: {
                                    LetterHeader(letter: String(localized: "Frequent"))
                                }
                            }
                            ForEach(sections) { section in
                                Section {
                                    ForEach(section.items) { contact in
                                        ContactRow(contact: contact)
                                    }
                                } header: {
                                    LetterHeader(letter: section.key)
                                }
                            }
                            Text("\(model.contacts.count) contacts")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.top, 8)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                    .animation(.smooth, value: filtered.map(\.id))
                }
            }
            .background { AppBackground() }
            .searchable(text: $query, prompt: "Search")
            .navigationTitle("Contacts")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(Sort.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                }
            }
        }
    }
}

private struct LetterHeader: View {
    let letter: String

    var body: some View {
        HStack {
            Text(letter)
                .font(.footnote.weight(.bold))
                .foregroundStyle(AppTheme.shared.accent)
                .frame(minWidth: 26)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .liquidGlass(in: Capsule())
            Spacer()
        }
        .padding(.top, 8)
    }
}

struct ContactRow: View {
    @Environment(AppModel.self) private var model
    let contact: Contact

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink {
                ContactDetail(contact: contact)
            } label: {
                HStack(spacing: 12) {
                    Avatar(text: contact.name, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(contact.name)
                            .font(.headline)
                            .lineLimit(1)
                        if let first = contact.nums.first {
                            Text(first)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let first = contact.nums.first {
                RoundAction(icon: "phone.fill") { model.dial(first) }
            }
        }
        .rowCard()
    }
}

struct ContactDetail: View {
    @Environment(AppModel.self) private var model
    let contact: Contact
    @State private var thread: String?
    @State private var showNotes = false

    private var key: String { AppModel.key(for: contact.nums.first ?? contact.name) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(AppTheme.shared.accent.opacity(0.14))
                            .frame(width: 132, height: 132)
                            .blur(radius: 16)
                        Avatar(text: contact.name, size: 104)
                    }
                    Text(contact.name)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    if model.isBlocked(contact.nums.first ?? "") {
                        Chip(text: String(localized: "Muted"), icon: "bell.slash.fill", tint: .orange)
                    }
                }
                .padding(.top, 12)

                if let first = contact.nums.first {
                    HStack(spacing: 10) {
                        bigAction("message.fill", "Message") { thread = first }
                        bigAction("phone.fill", "Call") { model.dial(first) }
                        bigAction("note.text", "Notes") { showNotes = true }
                    }
                }

                let notes = model.notes(for: key)
                if !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel(text: String(localized: "Notes"))
                        ForEach(notes) { note in
                            Text(note.body)
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .rowCard(tint: .teal)
                        }
                    }
                }

                VStack(spacing: 10) {
                    ForEach(contact.nums, id: \.self) { number in
                        HStack(spacing: 10) {
                            Text(number)
                                .font(.system(.body, design: .rounded))
                                .textSelection(.enabled)
                            Spacer()
                            RoundAction(icon: "message.fill") { thread = number }
                            RoundAction(icon: "phone.fill", filled: true) { model.dial(number) }
                        }
                        .rowCard()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AppBackground() }
        .navigationTitle(contact.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $thread) { number in
            ThreadView(addr: number)
        }
        .sheet(isPresented: $showNotes) {
            NotesSheet(key: key, title: contact.name)
        }
    }

    private func bigAction(_ icon: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            AppTheme.shared.tap()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.footnote.weight(.semibold))
            }
            .foregroundStyle(AppTheme.shared.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), interactive: true)
        }
        .buttonStyle(KeyPressStyle())
    }
}
