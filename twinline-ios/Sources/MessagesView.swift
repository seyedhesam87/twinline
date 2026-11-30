import SwiftUI

enum MessageFilter: String, CaseIterable, Identifiable {
    case all, unread, codes, pinned
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .all: return "All"
        case .unread: return "Unread"
        case .codes: return "Codes"
        case .pinned: return "Pinned"
        }
    }
    var icon: String {
        switch self {
        case .all: return "tray.full.fill"
        case .unread: return "envelope.badge.fill"
        case .codes: return "key.fill"
        case .pinned: return "pin.fill"
        }
    }
}

struct MessagesView: View {
    @Environment(AppModel.self) private var model
    @State private var showNew = false
    @State private var showCodes = false
    @State private var openThread: String?
    @State private var query = ""
    @State private var filter: MessageFilter = .all
    @State private var confirmDelete: Conversation?

    private func visible() -> [Conversation] {
        model.conversations().filter { c in
            let matches = query.isEmpty
                || c.title.localizedCaseInsensitiveContains(query)
                || c.last.body.localizedCaseInsensitiveContains(query)
            guard matches else { return false }
            switch filter {
            case .all: return true
            case .unread: return model.unreadCount(c.id) > 0
            case .codes: return c.messages.contains { $0.otp != nil }
            case .pinned: return model.pinned.contains(c.id)
            }
        }
    }

    var body: some View {
        let conversations = visible()
        NavigationStack {
            Group {
                if model.messages.isEmpty {
                    EmptyState(
                        icon: "message.fill",
                        title: "No messages yet",
                        text: "Texts that arrive on the other phone show up here."
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            FilterBar(filter: $filter)
                            if conversations.isEmpty {
                                if query.isEmpty {
                                    Text("Nothing here")
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 50)
                                } else {
                                    ContentUnavailableView.search(text: query)
                                }
                            }
                            ForEach(conversations) { conversation in
                                NavigationLink {
                                    ThreadView(addr: conversation.addr)
                                } label: {
                                    ConversationRow(conversation: conversation)
                                        .rowCard()
                                }
                                .buttonStyle(PressableCardStyle())
                                .contextMenu { menu(for: conversation) }
                                .scrollTransition(.animated(.smooth)) { content, phase in
                                    content
                                        .opacity(phase.isIdentity ? 1 : 0.35)
                                        .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                        .blur(radius: phase.isIdentity ? 0 : 2)
                                }
                                .transition(.asymmetric(
                                    insertion: .move(edge: .top).combined(with: .opacity),
                                    removal: .scale(scale: 0.9).combined(with: .opacity)))
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                    }
                    .animation(.spring(duration: 0.45, bounce: 0.2), value: conversations.map(\.id))
                    .animation(.smooth, value: model.unread)
                }
            }
            .background { AppBackground() }
            .animation(.smooth, value: model.messages.isEmpty)
            .searchable(text: $query, prompt: "Search messages")
            .navigationTitle("Messages")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showCodes = true } label: {
                        Image(systemName: "key.viewfinder")
                    }
                    Button { showNew = true } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    if model.totalUnread > 0 {
                        Button {
                            withAnimation(.smooth) { model.markAllRead() }
                        } label: {
                            Image(systemName: "envelope.open")
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .navigationDestination(item: $openThread) { addr in
                ThreadView(addr: addr)
            }
            .onChange(of: model.pendingOpen) { _, addr in
                if let addr { openThread = addr; model.pendingOpen = nil }
            }
            .sheet(isPresented: $showNew) {
                NewMessageSheet { number in openThread = number }
            }
            .sheet(isPresented: $showCodes) {
                CodesView()
            }
            .confirmationDialog("Delete this conversation from this iPhone?", isPresented: Binding(
                get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }
            ), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let c = confirmDelete { withAnimation(.smooth) { model.deleteConversation(c.id) } }
                }
            } message: {
                Text("The texts stay on the Android phone.")
            }
        }
    }

    @ViewBuilder
    private func menu(for c: Conversation) -> some View {
        Button {
            withAnimation(.smooth) { model.togglePin(c.id) }
        } label: {
            Label(model.pinned.contains(c.id) ? "Unpin" : "Pin", systemImage: model.pinned.contains(c.id) ? "pin.slash" : "pin")
        }
        Button {
            model.toggleMute(c.id)
        } label: {
            Label(model.muted.contains(c.id) ? "Unmute" : "Mute", systemImage: model.muted.contains(c.id) ? "bell" : "bell.slash")
        }
        if model.unreadCount(c.id) > 0 {
            Button { model.markRead(c.addr) } label: { Label("Mark as read", systemImage: "envelope.open") }
        }
        Button { model.dial(c.addr) } label: { Label("Call", systemImage: "phone") }
        Button(role: .destructive) { confirmDelete = c } label: { Label("Delete", systemImage: "trash") }
    }
}

/// Horizontal chips that filter the conversation list.
struct FilterBar: View {
    @Binding var filter: MessageFilter
    @Namespace private var ns

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MessageFilter.allCases) { item in
                    let on = filter == item
                    Button {
                        withAnimation(.spring(duration: 0.4, bounce: 0.3)) { filter = item }
                    } label: {
                        Label(item.title, systemImage: item.icon)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .background {
                                if on {
                                    Capsule().fill(AppTheme.shared.accent.gradient)
                                        .matchedGeometryEffect(id: "chip", in: ns)
                                } else {
                                    Capsule().fill(.ultraThinMaterial)
                                }
                            }
                    }
                    .buttonStyle(KeyPressStyle())
                }
            }
            .padding(.vertical, 2)
        }
        .sensoryFeedback(.selection, trigger: filter)
    }
}

struct ConversationRow: View {
    @Environment(AppModel.self) private var model
    let conversation: Conversation

    var body: some View {
        let unread = model.unreadCount(conversation.id)
        HStack(spacing: 12) {
            Avatar(text: conversation.title, size: 52)
                .overlay(alignment: .topTrailing) {
                    if unread > 0 {
                        Text(unread > 99 ? "99+" : "\(unread)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 20, minHeight: 20)
                            .background(Color.red.gradient, in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.6), lineWidth: 1))
                            .offset(x: 6, y: -4)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            content(unread: unread)
        }
    }

    private func content(unread: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text(conversation.title)
                    .font(.headline)
                    .fontWeight(unread > 0 ? .bold : .semibold)
                    .lineLimit(1)
                if model.pinned.contains(conversation.id) {
                    Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange)
                }
                if model.muted.contains(conversation.id) {
                    Image(systemName: "bell.slash.fill").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Text(shortDate(conversation.last.date))
                    .font(.caption)
                    .foregroundStyle(unread > 0 ? AppTheme.shared.accent : Color.secondary)
            }
            if let code = conversation.last.otp {
                Label(code, systemImage: "key.fill")
                    .font(.system(.callout, design: .monospaced).bold())
                    .foregroundStyle(AppTheme.shared.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(AppTheme.shared.accent.opacity(0.14), in: Capsule())
            }
            Text(conversation.last.body)
                .font(.subheadline)
                .foregroundStyle(unread > 0 ? Color.primary : Color.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }
}

/// Recent verification codes in one place, each with a copy button.
struct CodesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var copiedID: String?

    var body: some View {
        NavigationStack {
            Group {
                let items = model.recentCodes()
                if items.isEmpty {
                    EmptyState(icon: "key.fill", title: "No codes yet", text: "Verification codes from texts show up here.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(items) { sms in
                                Button {
                                    UIPasteboard.general.string = sms.otp
                                    withAnimation(.spring(duration: 0.3)) { copiedID = sms.id }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                        withAnimation(.spring(duration: 0.3)) { if copiedID == sms.id { copiedID = nil } }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Avatar(text: sms.name ?? model.name(for: sms.addr) ?? sms.addr, size: 42)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(sms.otp ?? "")
                                                .font(.system(.title3, design: .monospaced).bold())
                                            Text(sms.name ?? model.name(for: sms.addr) ?? sms.addr)
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 4) {
                                            Image(systemName: copiedID == sms.id ? "checkmark.circle.fill" : "doc.on.doc")
                                                .foregroundStyle(copiedID == sms.id ? Color.green : AppTheme.shared.accent)
                                                .contentTransition(.symbolEffect(.replace))
                                            Text(shortDate(sms.date)).font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                    .rowCard()
                                }
                                .buttonStyle(PressableCardStyle())
                                .sensoryFeedback(.success, trigger: copiedID)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                }
            }
            .background { AppBackground() }
            .navigationTitle("Codes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// Card that dips a little while pressed.
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(.spring(duration: 0.28, bounce: 0.35), value: configuration.isPressed)
    }
}

struct NewMessageSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var number = ""
    let onStart: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Phone number", text: $number)
                    .keyboardType(.phonePad)
                Button("Start conversation") {
                    let chosen = number
                    dismiss()
                    // Let the sheet finish closing before pushing the thread.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onStart(chosen) }
                }
                .disabled(AppModel.cleanNumber(number).isEmpty)
            }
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
        .presentationDetents([.medium])
    }
}

struct ThreadView: View {
    @Environment(AppModel.self) private var model
    let addr: String
    @State private var text = ""
    @State private var chosenSim: Int?
    @State private var sendTick = 0

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let items = model.messages(for: addr)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, sms in
                        if AppTheme.shared.showDayChips,
                           index == 0 || !Calendar.current.isDate(items[index - 1].date, inSameDayAs: sms.date) {
                            DayChip(date: sms.date)
                        }
                        Bubble(sms: sms, failed: model.failedMessageIDs.contains(sms.id))
                            .id(sms.id)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.8, anchor: sms.incoming ? .bottomLeading : .bottomTrailing)
                                    .combined(with: .opacity).combined(with: .move(edge: .bottom)),
                                removal: .opacity))
                    }
                }
                .animation(.spring(duration: 0.4, bounce: 0.25), value: items.map(\.id))
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .onAppear {
                model.openThreadKey = AppModel.key(for: addr)
                model.markRead(addr)
                DispatchQueue.main.async { scrollToEnd(proxy) }
            }
            .onDisappear { model.openThreadKey = nil }
            .onChange(of: items.count) { _, _ in
                withAnimation(.smooth) { scrollToEnd(proxy) }
                model.markRead(addr)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background { AppBackground() }
        .navigationTitle(model.title(forAddress: addr))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { model.toggleMute(AppModel.key(for: addr)) } label: {
                    Image(systemName: model.muted.contains(AppModel.key(for: addr)) ? "bell.slash.fill" : "bell")
                        .contentTransition(.symbolEffect(.replace))
                }
                Button { model.dial(addr) } label: {
                    Image(systemName: "phone")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { composer }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if text.isEmpty, !model.templates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.templates, id: \.self) { template in
                            Button {
                                withAnimation(.spring(duration: 0.35, bounce: 0.3)) { text = template }
                            } label: {
                                Text(template)
                                    .font(.footnote.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .liquidGlass(in: Capsule(), interactive: true)
                            }
                            .buttonStyle(KeyPressStyle())
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            composerBar
        }
        .animation(.spring(duration: 0.4, bounce: 0.2), value: text.isEmpty)
    }

    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if model.sims.count > 1 {
                Menu {
                    ForEach(model.sims) { sim in
                        Button("\(sim.label) \(sim.carrier)") { chosenSim = sim.sub }
                    }
                } label: {
                    Image(systemName: "simcard").font(.title3)
                }
            }
            TextField("Message", text: $text, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain)
            Button { send() } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title)
                    .symbolEffect(.bounce, value: sendTick)
                    .foregroundStyle(canSend ? AppTheme.shared.accent : Color.secondary.opacity(0.5))
                    .scaleEffect(canSend ? 1 : 0.85)
            }
            .disabled(!canSend)
            .animation(.spring(duration: 0.35, bounce: 0.4), value: canSend)
            .sensoryFeedback(.impact(weight: .light), trigger: sendTick)
        }
        .padding(10)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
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

/// Turns web links and phone numbers inside a text into tappable links.
func linkified(_ text: String) -> AttributedString {
    var out = AttributedString(text)
    let types = NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
    guard let detector = try? NSDataDetector(types: types) else { return out }
    let whole = NSRange(text.startIndex..., in: text)
    for match in detector.matches(in: text, range: whole) {
        guard let url = match.url,
              let range = Range(match.range, in: text),
              let attributed = Range(range, in: out) else { continue }
        out[attributed].link = url
        out[attributed].underlineStyle = .single
    }
    return out
}

struct Bubble: View {
    @Environment(AppModel.self) private var model
    let sms: Sms
    let failed: Bool
    @State private var copied = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            if !sms.incoming { Spacer(minLength: 40) }
            if failed {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
            }
            VStack(alignment: sms.incoming ? .leading : .trailing, spacing: 6) {
                Text(linkified(sms.body))
                    .font(AppTheme.shared.bubbleFont)
                    .textSelection(.enabled)
                if let code = sms.otp {
                    Button {
                        UIPasteboard.general.string = code
                        withAnimation(.spring(duration: 0.3)) { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            withAnimation(.spring(duration: 0.3)) { copied = false }
                        }
                    } label: {
                        if copied {
                            Label("Copied", systemImage: "checkmark")
                        } else {
                            Label("Copy code \(code)", systemImage: "doc.on.doc")
                        }
                    }
                    .sensoryFeedback(.success, trigger: copied) { _, new in new }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(sms.incoming ? Color.accentColor : Color.white)
                }
                Text(shortDate(sms.date))
                    .font(.caption2)
                    .foregroundStyle(sms.incoming ? Color.secondary : Color.white.opacity(0.8))
            }
            .padding(10)
            .padding(.horizontal, 4)
            .background {
                let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
                if sms.incoming {
                    shape.fill(.regularMaterial)
                        .overlay(shape.strokeBorder(.white.opacity(0.10), lineWidth: 1))
                } else {
                    shape.fill(LinearGradient(
                        colors: [AppTheme.shared.accent, AppTheme.shared.accent.opacity(0.78)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .foregroundStyle(sms.incoming ? Color.primary : Color.white)
            .contextMenu {
                Button { UIPasteboard.general.string = sms.body } label: { Label("Copy", systemImage: "doc.on.doc") }
                if let code = sms.otp {
                    Button { UIPasteboard.general.string = code } label: { Label("Copy code", systemImage: "key") }
                }
                ShareLink(item: sms.body) { Label("Share", systemImage: "square.and.arrow.up") }
                Button(role: .destructive) {
                    withAnimation(.smooth) { model.deleteMessage(sms.id) }
                } label: { Label("Delete", systemImage: "trash") }
            }
            if sms.incoming { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity, alignment: sms.incoming ? .leading : .trailing)
    }
}
