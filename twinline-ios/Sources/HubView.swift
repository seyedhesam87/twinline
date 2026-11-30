import SwiftUI

/// The sheet behind the sparkles button: everything worth a glance in one place.
struct HubView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var openThread: String?
    @State private var showStats = false
    @State private var showStarred = false
    @State private var showNotes = false
    @State private var showArchive = false
    @State private var showScheduled = false
    @State private var showJournal = false
    @State private var copied: String?

    var body: some View {
        let stats = model.stats()
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        StatTile(value: "\(stats.unread)", caption: "Unread", icon: "envelope.badge.fill", tint: .red)
                        StatTile(value: "\(stats.codesToday)", caption: "Codes today", icon: "lock.shield.fill")
                        StatTile(value: "\(stats.missedToday)", caption: "Missed calls today", icon: "phone.arrow.down.left.fill", tint: .orange)
                        StatTile(value: "\(stats.scheduled)", caption: "Scheduled texts", icon: "clock.badge.checkmark", tint: .purple)
                    }

                    if let code = latestCode {
                        codeCard(code)
                    }

                    shortcuts

                    if let newest = model.newestUnread {
                        newestCard(newest)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .background { AppBackground() }
            .navigationTitle("Overview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.refreshNow()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .disabled(model.link != .linked)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showStats) { StatsSheet() }
            .sheet(isPresented: $showStarred) { StarredSheet(openThread: $openThread) }
            .sheet(isPresented: $showNotes) { AllNotesSheet(openThread: $openThread) }
            .sheet(isPresented: $showArchive) { ArchiveSheet(openThread: $openThread) }
            .sheet(isPresented: $showScheduled) { ScheduledSheet() }
            .sheet(isPresented: $showJournal) { JournalSheet() }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(30)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(model.link == .linked ? Color.green.opacity(0.18) : Color.orange.opacity(0.18))
                    .frame(width: 58, height: 58)
                Image(systemName: model.link == .linked ? "wifi" : "wifi.slash")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(model.link == .linked ? .green : .orange)
                    .symbolEffect(.variableColor.iterative, isActive: model.link == .connecting)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(model.androidName ?? model.pairing?.androidName ?? String(localized: "Android phone"))
                    .font(.headline)
                Text(statusLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .rowCard()
    }

    private var statusLine: String {
        switch model.link {
        case .linked:
            if let uptime = model.linkUptime {
                return String(format: String(localized: "Connected for %@"), duration(Int(uptime)))
            }
            return String(localized: "Linked")
        case .connecting: return String(localized: "Connecting…")
        case .scanning, .idle: return String(localized: "Out of reach")
        case .bluetoothOff: return String(localized: "Bluetooth is off")
        case .unauthorized: return String(localized: "Bluetooth not allowed")
        }
    }

    private var latestCode: Sms? {
        model.messages.last { $0.otp != nil && Date().timeIntervalSince($0.date) < 900 }
    }

    private func codeCard(_ sms: Sms) -> some View {
        let code = sms.otp ?? ""
        return Button {
            UIPasteboard.general.string = code
            copied = code
            AppTheme.shared.success()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                withAnimation(.smooth) { if copied == code { copied = nil } }
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "lock.shield.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(AppTheme.shared.accentGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(copied == code ? String(localized: "Copied") : String(localized: "Latest code"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(code)
                        .font(.system(.title2, design: .monospaced).bold())
                        .contentTransition(.numericText())
                    Text(sms.name ?? model.name(for: sms.addr) ?? sms.addr)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: copied == code ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.title3)
                    .foregroundStyle(AppTheme.shared.accent)
            }
            .rowCard(tint: AppTheme.shared.accent)
        }
        .buttonStyle(RowPressStyle())
    }

    private var shortcuts: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            shortcut("star.fill", "Starred", "\(model.stats().starred)", .yellow) { showStarred = true }
            shortcut("note.text", "Notes", "\(model.stats().notes)", .teal) { showNotes = true }
            shortcut("archivebox.fill", "Archive", "\(model.archivedConversations().count)", .gray) { showArchive = true }
            shortcut("clock.badge.checkmark", "Scheduled", "\(model.stats().scheduled)", .purple) { showScheduled = true }
            shortcut("waveform.path.ecg", "Statistics", "", .blue) { showStats = true }
            shortcut("antenna.radiowaves.left.and.right", "Link log", "\(model.linkLog.count)", .indigo) { showJournal = true }
        }
    }

    private func shortcut(_ icon: String, _ title: String, _ badge: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            AppTheme.shared.tap()
            action()
        } label: {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.15), in: Circle())
                Text(LocalizedStringKey(title))
                    .font(.caption.weight(.semibold))
                if !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background {
                let shape = RoundedRectangle(cornerRadius: AppTheme.shared.corner, style: .continuous)
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1))
            }
        }
        .buttonStyle(RowPressStyle())
    }

    private func newestCard(_ sms: Sms) -> some View {
        Button {
            openThread = sms.addr
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Avatar(text: sms.name ?? model.name(for: sms.addr) ?? sms.addr, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sms.name ?? model.name(for: sms.addr) ?? sms.addr)
                        .font(.subheadline.weight(.semibold))
                    Text(sms.body)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .rowCard()
        }
        .buttonStyle(RowPressStyle())
    }
}

// MARK: - Starred

struct StarredSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var openThread: String?

    var body: some View {
        NavigationStack {
            Group {
                let items = model.starredMessages()
                if items.isEmpty {
                    EmptyState(icon: "star", title: "No starred texts", text: "Long-press a text in a chat and tap Star to keep it here.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(items) { sms in
                                Button {
                                    openThread = sms.addr
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(sms.name ?? model.name(for: sms.addr) ?? sms.addr)
                                                .font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Text(shortDate(sms.date)).font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Text(sms.body)
                                            .font(.subheadline)
                                            .lineLimit(3)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .rowCard()
                                }
                                .buttonStyle(RowPressStyle())
                                .contextMenu {
                                    Button {
                                        model.setStarred(sms, false)
                                    } label: {
                                        Label("Remove star", systemImage: "star.slash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
            .background { AppBackground() }
            .navigationTitle("Starred")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationCornerRadius(30)
    }
}

// MARK: - Notes

struct AllNotesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var openThread: String?

    var body: some View {
        NavigationStack {
            Group {
                if model.notes.isEmpty {
                    EmptyState(icon: "note.text", title: "No notes yet", text: "Open a chat, tap the menu and choose Notes to keep something about that person.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(model.notes.sorted { $0.updated > $1.updated }) { note in
                                Button {
                                    openThread = note.key
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(note.title).font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Text(relative(note.updated)).font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Text(note.body).font(.subheadline).lineLimit(4).multilineTextAlignment(.leading)
                                    }
                                    .rowCard(tint: .teal)
                                }
                                .buttonStyle(RowPressStyle())
                                .contextMenu {
                                    Button(role: .destructive) {
                                        model.deleteNote(note)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
            .background { AppBackground() }
            .navigationTitle("Notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationCornerRadius(30)
    }
}

// MARK: - Archive

struct ArchiveSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var openThread: String?

    var body: some View {
        NavigationStack {
            Group {
                let items = model.archivedConversations()
                if items.isEmpty {
                    EmptyState(icon: "archivebox", title: "Nothing archived", text: "Long-press a conversation and choose Archive to move it here.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(items) { conversation in
                                Button {
                                    openThread = conversation.addr
                                    dismiss()
                                } label: {
                                    ConversationRow(conversation: conversation)
                                        .rowCard()
                                }
                                .buttonStyle(RowPressStyle())
                                .contextMenu {
                                    Button {
                                        model.setArchived(conversation.id, false)
                                    } label: {
                                        Label("Unarchive", systemImage: "tray.and.arrow.up")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
            .background { AppBackground() }
            .navigationTitle("Archive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationCornerRadius(30)
    }
}

// MARK: - Scheduled

struct ScheduledSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.scheduled.isEmpty {
                    EmptyState(icon: "clock.badge.checkmark", title: "Nothing scheduled", text: "In a chat, tap the menu and choose Schedule a text.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(model.scheduled) { item in
                                HStack(spacing: 12) {
                                    Image(systemName: "clock.fill")
                                        .foregroundStyle(.purple)
                                        .frame(width: 40, height: 40)
                                        .background(Color.purple.opacity(0.14), in: Circle())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(model.title(forAddress: item.addr)).font(.subheadline.weight(.semibold))
                                        Text(item.body).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                        Text(item.due.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.purple)
                                    }
                                    Spacer()
                                    Button {
                                        model.cancelScheduled(item)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .rowCard()
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
            .background { AppBackground() }
            .navigationTitle("Scheduled")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationCornerRadius(30)
    }
}

// MARK: - Journal

struct JournalSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.linkLog.isEmpty {
                    EmptyState(icon: "antenna.radiowaves.left.and.right", title: "Nothing logged yet", text: "Every time the phones find each other or lose the link, it is written here.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(model.linkLog) { event in
                                HStack(spacing: 12) {
                                    Image(systemName: event.kind == "linked" ? "link.circle.fill" : "link.slash.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(event.kind == "linked" ? .green : .orange)
                                        .frame(width: 36, height: 36)
                                        .background((event.kind == "linked" ? Color.green : Color.orange).opacity(0.13), in: Circle())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.kind == "linked" ? LocalizedStringKey("Linked") : LocalizedStringKey("Lost the link"))
                                            .font(.subheadline.weight(.semibold))
                                        if let detail = event.detail, !detail.isEmpty {
                                            Text(detail).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Text(preciseTime(event.date)).font(.caption2).foregroundStyle(.secondary)
                                }
                                .rowCard()
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
            .background { AppBackground() }
            .navigationTitle("Link log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationCornerRadius(30)
    }
}

// MARK: - Statistics

struct StatsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let stats = model.stats()
        let week = model.weeklyVolume()
        let peak = max(1, week.map(\.1).max() ?? 1)
        let senders = model.topSenders()

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        StatTile(value: "\(model.messages.count)", caption: "Texts kept", icon: "tray.full.fill")
                        StatTile(value: "\(stats.conversations)", caption: "Conversations", icon: "bubble.left.and.bubble.right.fill", tint: .indigo)
                        StatTile(value: "\(stats.starred)", caption: "Starred", icon: "star.fill", tint: .yellow)
                        StatTile(value: "\(model.calls.count)", caption: "Calls", icon: "phone.fill", tint: .green)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Last seven days").font(.headline)
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(week, id: \.0) { day, count in
                                VStack(spacing: 6) {
                                    Text("\(count)")
                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                        .foregroundStyle(.secondary)
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(AppTheme.shared.accentGradient)
                                        .frame(height: max(6, 90 * CGFloat(count) / CGFloat(peak)))
                                    Text(day.formatted(.dateTime.weekday(.narrow)))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: 130, alignment: .bottom)
                        .padding(12)
                        .background {
                            RoundedRectangle(cornerRadius: AppTheme.shared.corner, style: .continuous)
                                .fill(.ultraThinMaterial)
                        }
                    }

                    if !senders.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Who writes the most").font(.headline)
                            let top = max(1, senders.first?.1 ?? 1)
                            ForEach(senders, id: \.0) { who, count in
                                HStack(spacing: 10) {
                                    Avatar(text: who, size: 30)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(who).font(.subheadline.weight(.medium)).lineLimit(1)
                                            Spacer()
                                            Text("\(count)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                                        }
                                        MeterBar(value: Double(count) / Double(top))
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .background {
                            RoundedRectangle(cornerRadius: AppTheme.shared.corner, style: .continuous)
                                .fill(.ultraThinMaterial)
                        }
                    }

                    Text("Everything here is counted on this iPhone from the texts it has synced.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background { AppBackground() }
            .navigationTitle("Statistics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationCornerRadius(30)
    }
}
