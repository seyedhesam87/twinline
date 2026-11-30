import SwiftUI

struct MessagesView: View {
    @Environment(AppModel.self) private var model
    @State private var showNew = false
    @State private var showHub = false
    @State private var openThread: String?
    @State private var query = ""
    @State private var filter = Filter.all

    private enum Filter: String, CaseIterable, Identifiable {
        case all, unread, codes, starred
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .all: return "All"
            case .unread: return "Unread"
            case .codes: return "Codes"
            case .starred: return "Starred"
            }
        }
        var icon: String {
            switch self {
            case .all: return "tray.full"
            case .unread: return "envelope.badge"
            case .codes: return "lock.shield"
            case .starred: return "star"
            }
        }
    }

    private var conversations: [Conversation] {
        let base = model.activeConversations()
        let filtered: [Conversation]
        switch filter {
        case .all: filtered = base
        case .unread: filtered = base.filter { $0.unread > 0 }
        case .codes: filtered = base.filter(\.hasCode)
        case .starred: filtered = base.filter(\.starred)
        }
        guard !query.isEmpty else { return filtered }
        return filtered.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.last.body.localizedCaseInsensitiveContains(query)
                || $0.messages.contains { $0.body.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if conversations.isEmpty {
                    if query.isEmpty && filter == .all {
                        EmptyState(
                            icon: "message.fill",
                            title: "No messages yet",
                            text: "Texts that arrive on the other phone show up here."
                        )
                    } else {
                        ContentUnavailableView.search(text: query.isEmpty ? String(localized: "Nothing here yet") : query)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            filterBar
                            ForEach(conversations) { conversation in
                                NavigationLink {
                                    ThreadView(addr: conversation.addr)
                                } label: {
                                    ConversationRow(conversation: conversation)
                                        .rowCard()
                                }
                                .buttonStyle(RowPressStyle())
                                .contextMenu {
                                    Button {
                                        model.setArchived(conversation.id, true)
                                    } label: {
                                        Label("Archive", systemImage: "archivebox")
                                    }
                                    Button {
                                        model.markRead(conversation.id)
                                    } label: {
                                        Label("Mark as read", systemImage: "envelope.open")
                                    }
                                    if model.isBlocked(conversation.addr) {
                                        Button {
                                            model.setBlocked(conversation.addr, false)
                                        } label: {
                                            Label("Unmute notifications", systemImage: "bell")
                                        }
                                    } else {
                                        Button {
                                            model.setBlocked(conversation.addr, true)
                                        } label: {
                                            Label("Mute notifications", systemImage: "bell.slash")
                                        }
                                    }
                                    Divider()
                                    Button(role: .destructive) {
                                        model.deleteConversation(conversation.id)
                                    } label: {
                                        Label("Delete conversation", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                    }
                    .animation(.smooth, value: conversations.map(\.id))
                }
            }
            .background { AppBackground() }
            .animation(.smooth, value: conversations.isEmpty)
            .searchable(text: $query, prompt: "Search messages")
            .navigationTitle("Messages")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showHub = true } label: {
                        Image(systemName: "sparkles")
                            .symbolEffect(.pulse, options: .repeating, isActive: model.unreadTotal > 0 && AppTheme.shared.livingAnimations)
                    }
                    .accessibilityLabel("Overview")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .navigationDestination(item: $openThread) { addr in
                ThreadView(addr: addr)
            }
            .sheet(isPresented: $showNew) {
                NewMessageSheet { number in openThread = number }
            }
            .sheet(isPresented: $showHub) {
                HubView(openThread: $openThread)
            }
            .onAppear {
                if let pending = model.pendingOpenThread {
                    model.pendingOpenThread = nil
                    openThread = pending
                }
            }
            .onChange(of: model.pendingOpenThread) { _, pending in
                guard let pending else { return }
                model.pendingOpenThread = nil
                openThread = pending
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases) { item in
                    Button {
                        AppTheme.shared.selection()
                        withAnimation(.spring(duration: 0.35, bounce: 0.3)) { filter = item }
                    } label: {
                        Chip(text: filterTitle(item), icon: item.icon, selected: filter == item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }

    private func filterTitle(_ item: Filter) -> String {
        switch item {
        case .all: return String(localized: "All")
        case .unread: return String(localized: "Unread")
        case .codes: return String(localized: "Codes")
        case .starred: return String(localized: "Starred")
        }
    }
}

struct ConversationRow: View {
    let conversation: Conversation

    var body: some View {
        HStack(spacing: 12) {
            Avatar(text: conversation.title, size: 52, unread: conversation.unread)
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(conversation.title)
                    .font(conversation.unread > 0 ? .headline : .subheadline.weight(.semibold))
                    .lineLimit(1)
                if conversation.starred {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(.yellow)
                        .transition(.scale)
                }
                Spacer()
                Text(shortDate(conversation.last.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let code = conversation.last.otp {
                Label(code, systemImage: "lock.shield.fill")
                    .font(.system(.callout, design: .monospaced).bold())
                    .foregroundStyle(AppTheme.shared.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(AppTheme.shared.accent.opacity(0.14), in: Capsule())
                    .contentTransition(.numericText())
            }
            HStack(spacing: 5) {
                if !conversation.last.incoming {
                    Image(systemName: "arrowshape.turn.up.right.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(conversation.last.body)
                    .font(.subheadline)
                    .foregroundStyle(conversation.unread > 0 ? .primary : .secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
    }
}

struct NewMessageSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var number = ""
    @State private var query = ""
    let onStart: (String) -> Void

    private var suggestions: [Contact] {
        let text = query.trimmingCharacters(in: .whitespaces)
        let digits = AppModel.cleanNumber(text)
        guard !text.isEmpty || !digits.isEmpty else { return [] }
        return Array(
            model.contacts.filter { contact in
                contact.name.localizedCaseInsensitiveContains(text)
                    || (!digits.isEmpty && contact.nums.contains { AppModel.cleanNumber($0).contains(digits) })
            }
            .prefix(6)
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Phone number") {
                    TextField("Phone number", text: $number)
                        .keyboardType(.phonePad)
                        .font(.system(.title3, design: .rounded))
                }
                if !suggestions.isEmpty {
                    Section("Contacts") {
                        ForEach(suggestions) { contact in
                            Button {
                                if let first = contact.nums.first { start(first) }
                            } label: {
                                HStack(spacing: 10) {
                                    Avatar(text: contact.name, size: 32)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(contact.name).foregroundStyle(.primary)
                                        if let first = contact.nums.first {
                                            Text(first).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Section {
                    Button("Start conversation") { start(number) }
                        .disabled(AppModel.cleanNumber(number).isEmpty)
                }
            }
            .searchable(text: $query, prompt: "Search contacts")
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("New message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
    }

    private func start(_ value: String) {
        let chosen = value
        dismiss()
        // Let the sheet finish closing before pushing the thread.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onStart(chosen) }
    }
}

struct ThreadView: View {
    @Environment(AppModel.self) private var model
    let addr: String
    @State private var text = ""
    @State private var chosenSim: Int?
    @State private var sendTick = 0
    @State private var showSchedule = false
    @State private var showNotes = false
    @State private var showInfo = false
    @State private var copiedID: String?
    @FocusState private var fieldFocused: Bool

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var key: String { AppModel.key(for: addr) }
    private var notesCount: Int { model.notes(for: key).count }

    var body: some View {
        let items = model.messages(for: addr)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, sms in
                        if AppTheme.shared.showDayChips,
                           index == 0 || !Calendar.current.isDate(items[index - 1].date, inSameDayAs: sms.date) {
                            DayChip(date: sms.date)
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }
                        Bubble(sms: sms, failed: model.failedMessageIDs.contains(sms.id), copiedID: $copiedID)
                            .id(sms.id)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.8, anchor: sms.incoming ? .bottomLeading : .bottomTrailing)
                                    .combined(with: .opacity).combined(with: .move(edge: .bottom)),
                                removal: .opacity))
                            .contextMenu {
                                Button {
                                    UIPasteboard.general.string = sms.body
                                    copiedID = sms.id
                                    AppTheme.shared.success()
                                } label: {
                                    Label("Copy", systemImage: "doc.on.doc")
                                }
                                if let code = sms.otp {
                                    Button {
                                        UIPasteboard.general.string = code
                                        copiedID = sms.id
                                        AppTheme.shared.success()
                                    } label: {
                                        Label("Copy code", systemImage: "lock.shield")
                                    }
                                }
                                Button {
                                    model.setStarred(sms, !sms.starred)
                                } label: {
                                    Label(sms.starred ? "Remove star" : "Star", systemImage: sms.starred ? "star.slash" : "star")
                                }
                                if sms.incoming {
                                    Button {
                                        model.dial(sms.addr)
                                    } label: {
                                        Label("Call", systemImage: "phone")
                                    }
                                }
                                Divider()
                                Button(role: .destructive) {
                                    model.deleteMessage(sms)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
                .animation(.spring(duration: 0.4, bounce: 0.25), value: items.map(\.id))
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .onAppear {
                model.openThread = key
                model.markRead(key)
                DispatchQueue.main.async { scrollToEnd(proxy) }
                if model.pendingReplyFocus {
                    model.pendingReplyFocus = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { fieldFocused = true }
                }
            }
            .onDisappear { model.openThread = nil }
            .onChange(of: items.count) { _, _ in
                model.markRead(key)
                withAnimation(.smooth) { scrollToEnd(proxy) }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background { AppBackground() }
        .navigationTitle(model.title(forAddress: addr))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { model.dial(addr) } label: {
                        Label("Call", systemImage: "phone")
                    }
                    Button { showSchedule = true } label: {
                        Label("Schedule a text", systemImage: "clock.badge.checkmark")
                    }
                    Button { showNotes = true } label: {
                        Label(notesCount > 0 ? "Notes (\(notesCount))" : "Notes", systemImage: "note.text")
                    }
                    Button {
                        model.setArchived(key, true)
                    } label: {
                        Label("Archive", systemImage: "archivebox")
                    }
                    if model.isBlocked(addr) {
                        Button { model.setBlocked(addr, false) } label: {
                            Label("Unmute notifications", systemImage: "bell")
                        }
                    } else {
                        Button { model.setBlocked(addr, true) } label: {
                            Label("Mute notifications", systemImage: "bell.slash")
                        }
                    }
                    Button { showInfo = true } label: {
                        Label("Details", systemImage: "info.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { composer(items: items) }
        .sheet(isPresented: $showSchedule) {
            ScheduleSheet(addr: addr, draft: text, sub: chosenSim ?? model.defaultSim) { date, body in
                model.scheduleSms(to: addr, body: body, sub: chosenSim ?? model.defaultSim, at: date)
            }
        }
        .sheet(isPresented: $showNotes) {
            NotesSheet(key: key, title: model.title(forAddress: addr))
        }
        .sheet(isPresented: $showInfo) {
            ThreadInfoSheet(addr: addr)
        }
    }

    @ViewBuilder
    private func composer(items: [Sms]) -> some View {
        VStack(spacing: 8) {
            let pending = model.scheduled.filter { AppModel.key(for: $0.addr) == key }
            if let next = pending.first {
                HStack(spacing: 6) {
                    Image(systemName: "clock.badge.checkmark")
                    Text("Scheduled for \(next.due.formatted(date: .abbreviated, time: .shortened))")
                    Spacer()
                    Button {
                        model.cancelScheduled(next)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if canSend {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(model.quickReplies, id: \.self) { reply in
                            Button {
                                AppTheme.shared.tap()
                                withAnimation(.spring(duration: 0.3, bounce: 0.35)) { text = reply }
                            } label: {
                                Chip(text: reply, icon: "bolt.fill")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .scrollClipDisabled()
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            HStack(alignment: .bottom, spacing: 8) {
                if model.sims.count > 1 {
                    Menu {
                        Button("Phone default") { chosenSim = nil }
                        ForEach(model.sims) { sim in
                            Button("\(sim.label) \(sim.carrier)") { chosenSim = sim.sub }
                        }
                    } label: {
                        VStack(spacing: 1) {
                            Image(systemName: "simcard").font(.title3)
                            Text(simLabel).font(.system(size: 8, weight: .bold))
                        }
                        .foregroundStyle(AppTheme.shared.accent)
                    }
                }
                TextField("Message", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                Button {
                    AppTheme.shared.tap(.medium)
                    send()
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title)
                        .symbolEffect(.bounce, value: sendTick)
                }
                .disabled(!canSend)
                .animation(.smooth, value: canSend)
            }
            .padding(10)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 26))
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
        .animation(.smooth, value: canSend)
        .animation(.smooth, value: model.scheduled.count)
    }

    private var simLabel: String {
        guard let chosenSim, let sim = model.sims.first(where: { $0.sub == chosenSim }) else { return "SIM" }
        return "\(sim.slot + 1)"
    }

    private func send() {
        model.sendSms(to: addr, body: text, sub: chosenSim ?? model.defaultSim)
        text = ""
        sendTick += 1
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        guard let last = model.messages(for: addr).last else { return }
        proxy.scrollTo(last.id, anchor: .bottom)
    }
}

struct Bubble: View {
    let sms: Sms
    let failed: Bool
    @Binding var copiedID: String?
    @State private var copied = false

    private var showsCopied: Bool { copied || copiedID == sms.id }

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            if !sms.incoming { Spacer(minLength: 40) }
            if failed {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
                    .symbolEffect(.bounce, value: failed)
            }
            VStack(alignment: sms.incoming ? .leading : .trailing, spacing: 6) {
                Text(sms.body)
                    .font(AppTheme.shared.bubbleFont)
                    .textSelection(.enabled)
                if let code = sms.otp {
                    Button {
                        UIPasteboard.general.string = code
                        withAnimation(.spring(duration: 0.3)) { copied = true }
                        AppTheme.shared.success()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            withAnimation(.spring(duration: 0.3)) { copied = false }
                        }
                    } label: {
                        if copied {
                            Label("Copied", systemImage: "checkmark")
                                .transition(.symbolEffect(.replace))
                        } else {
                            Label("Copy code \(code)", systemImage: "doc.on.doc")
                        }
                    }
                    .sensoryFeedback(trigger: copied) { _, new in new ? .success : nil }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(sms.incoming ? Color.accentColor : Color.white)
                }
                HStack(spacing: 4) {
                    if sms.starred {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                    }
                    Text(shortDate(sms.date))
                        .font(.caption2)
                        .foregroundStyle(sms.incoming ? Color.secondary : Color.white.opacity(0.8))
                    if showsCopied {
                        Image(systemName: "doc.on.doc.fill")
                            .font(.caption2)
                            .foregroundStyle(sms.incoming ? Color.secondary : Color.white.opacity(0.8))
                            .transition(.scale)
                    }
                }
            }
            .padding(10)
            .padding(.horizontal, 4)
            .background {
                let shape = RoundedRectangle(cornerRadius: AppTheme.shared.corner, style: .continuous)
                if sms.incoming {
                    shape.fill(.regularMaterial)
                        .overlay(shape.strokeBorder(.white.opacity(0.10), lineWidth: 1))
                } else {
                    shape.fill(AppTheme.shared.accentGradient)
                }
            }
            .foregroundStyle(sms.incoming ? Color.primary : Color.white)
            .shadow(color: sms.incoming ? .clear : AppTheme.shared.accent.opacity(0.28), radius: 8, y: 3)
            if sms.incoming { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity, alignment: sms.incoming ? .leading : .trailing)
    }
}

/// Pick a date and time and keep the draft for later.
struct ScheduleSheet: View {
    @Environment(\.dismiss) private var dismiss
    let addr: String
    @State var draft: String
    let sub: Int
    let onSchedule: (Date, String) -> Void
    @State private var date = Date().addingTimeInterval(3600)
    @State private var text: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("When") {
                    DatePicker("Send at", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                }
                Section("Text") {
                    TextField("Message", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section {
                    Button("Schedule") {
                        onSchedule(date, text)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("TwinLine sends it when the phones are linked and the app is open, so a text that is due while the app is closed goes out the next time you open it.")
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("Schedule a text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { text = draft }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
    }
}

/// Private notes for one person, kept on this iPhone only.
struct NotesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let key: String
    let title: String
    @State private var draft = ""
    @State private var editing: Note?

    var body: some View {
        NavigationStack {
            List {
                Section("New note") {
                    TextField("What should I remember?", text: $draft, axis: .vertical)
                        .lineLimit(2...6)
                    Button("Save note") {
                        model.saveNote(key: key, title: title, body: draft, id: editing?.id)
                        draft = ""
                        editing = nil
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                let items = model.notes(for: key)
                if items.isEmpty {
                    Section {
                        Text("No notes yet. Notes stay on this iPhone.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Notes") {
                        ForEach(items) { note in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(note.body)
                                Text(relative(note.updated))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    model.deleteNote(note)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    draft = note.body
                                    editing = note
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
    }
}

/// Small facts about the conversation, and the actions that change it.
struct ThreadInfoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let addr: String

    private var items: [Sms] { model.messages(for: addr) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Avatar(text: model.title(forAddress: addr), size: 60)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.title(forAddress: addr)).font(.headline)
                            Text(addr).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section("Summary") {
                    LabeledContent("Messages", value: "\(items.count)")
                    LabeledContent("From them", value: "\(items.filter(\.incoming).count)")
                    LabeledContent("From you", value: "\(items.filter { !$0.incoming }.count)")
                    LabeledContent("Codes", value: "\(items.filter { $0.otp != nil }.count)")
                    if let first = items.first {
                        LabeledContent("First message", value: shortDate(first.date))
                    }
                    if let last = items.last {
                        LabeledContent("Last message", value: shortDate(last.date))
                    }
                }
                Section {
                    Toggle("Mute notifications", isOn: Binding(
                        get: { model.isBlocked(addr) },
                        set: { model.setBlocked(addr, $0) }
                    ))
                    Button("Archive") {
                        model.setArchived(AppModel.key(for: addr), true)
                        dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
    }
}
