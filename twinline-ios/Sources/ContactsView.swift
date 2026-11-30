import SwiftUI

struct ContactsView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""

    private var filtered: [Contact] {
        let text = query.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return model.contacts }
        let digits = AppModel.cleanNumber(text)
        return model.contacts.filter { contact in
            contact.name.localizedCaseInsensitiveContains(text)
                || (!digits.isEmpty && contact.nums.contains { AppModel.cleanNumber($0).contains(digits) })
        }
    }

    private var favoriteContacts: [Contact] {
        model.contacts.filter { model.favorites.contains($0.id) }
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
                            if query.isEmpty, !favoriteContacts.isEmpty {
                                FavoritesStrip(contacts: favoriteContacts)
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
        .contextMenu {
            Button {
                withAnimation(.spring(duration: 0.4, bounce: 0.3)) { model.toggleFavorite(contact.id) }
            } label: {
                Label(model.favorites.contains(contact.id) ? "Remove from favorites" : "Add to favorites",
                      systemImage: model.favorites.contains(contact.id) ? "star.slash" : "star")
            }
        }
    }
}

struct ContactDetail: View {
    @Environment(AppModel.self) private var model
    let contact: Contact
    @State private var thread: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    Avatar(text: contact.name, size: 104)
                    Text(contact.name)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 12)

                if let first = contact.nums.first {
                    HStack(spacing: 12) {
                        bigAction("message.fill", "Message") { thread = first }
                        bigAction("phone.fill", "Call") { model.dial(first) }
                        bigAction(model.favorites.contains(contact.id) ? "star.fill" : "star", "Favorite") {
                            withAnimation(.spring(duration: 0.4, bounce: 0.3)) { model.toggleFavorite(contact.id) }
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
    }

    private func bigAction(_ icon: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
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

/// Round shortcuts to favorite people: tap to call.
struct FavoritesStrip: View {
    @Environment(AppModel.self) private var model
    let contacts: [Contact]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: String(localized: "Favorites"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(contacts) { contact in
                        Button {
                            if let number = contact.nums.first { model.dial(number) }
                        } label: {
                            VStack(spacing: 5) {
                                Avatar(text: contact.name, size: 58)
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "phone.fill")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 20, height: 20)
                                            .background(Color.green.gradient, in: Circle())
                                    }
                                Text(contact.name.split(separator: " ").first.map(String.init) ?? contact.name)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                                    .frame(width: 64)
                            }
                        }
                        .buttonStyle(KeyPressStyle())
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.3), value: contacts.map(\.id))
    }
}
