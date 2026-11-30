import SwiftUI

struct MessagesView: View {
    @Environment(AppModel.self) private var model
    @State private var showNew = false
    @State private var openThread: String?
    @State private var query = ""

    var body: some View {
        let conversations = model.conversations().filter {
            query.isEmpty
                || $0.title.localizedCaseInsensitiveContains(query)
                || $0.last.body.localizedCaseInsensitiveContains(query)
        }
        NavigationStack {
            Group {
                if conversations.isEmpty {
                    if query.isEmpty {
                        EmptyState(
                            icon: "message.fill",
                            title: "No messages yet",
                            text: "Texts that arrive on the other phone show up here."
                        )
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(conversations) { conversation in
                                NavigationLink {
                                    ThreadView(addr: conversation.addr)
                                } label: {
                                    ConversationRow(conversation: conversation)
                                        .rowCard()
                                }
                                .buttonStyle(.plain)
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
        }
    }
}

struct ConversationRow: View {
    let conversation: Conversation

    var body: some View {
        HStack(spacing: 12) {
            Avatar(text: conversation.title, size: 52)
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(conversation.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(shortDate(conversation.last.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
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
            .onAppear { DispatchQueue.main.async { scrollToEnd(proxy) } }
            .onChange(of: items.count) { _, _ in
                withAnimation(.smooth) { scrollToEnd(proxy) }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background { AppBackground() }
        .navigationTitle(model.title(forAddress: addr))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.dial(addr) } label: {
                    Image(systemName: "phone")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { composer }
    }

    private var composer: some View {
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
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .animation(.smooth, value: canSend)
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

struct Bubble: View {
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
                Text(sms.body)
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
            if sms.incoming { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity, alignment: sms.incoming ? .leading : .trailing)
    }
}
