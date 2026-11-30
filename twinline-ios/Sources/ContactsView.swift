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

    var body: some View {
        NavigationStack {
            Group {
                if model.contacts.isEmpty {
                    ContentUnavailableView(
                        "No contacts yet",
                        systemImage: "person.2",
                        description: Text("Contacts from the other phone show up here after the first sync.")
                    )
                } else {
                    List(filtered) { contact in
                        NavigationLink {
                            ContactDetail(contact: contact)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(contact.name)
                                if let first = contact.nums.first {
                                    Text(first)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .searchable(text: $query, prompt: "Search")
                }
            }
            .navigationTitle("Contacts")
        }
    }
}

struct ContactDetail: View {
    @Environment(AppModel.self) private var model
    let contact: Contact
    @State private var thread: String?

    var body: some View {
        List {
            ForEach(contact.nums, id: \.self) { number in
                HStack(spacing: 16) {
                    Text(number)
                    Spacer()
                    Button { thread = number } label: {
                        Image(systemName: "message")
                    }
                    .buttonStyle(.borderless)
                    Button { model.dial(number) } label: {
                        Image(systemName: "phone.fill")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .navigationTitle(contact.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $thread) { number in
            ThreadView(addr: number)
        }
    }
}
