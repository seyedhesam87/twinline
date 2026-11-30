import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmUnpair = false
    @State private var confirmWipe = false
    @State private var backupURL: URL?
    @State private var showQuickReplyEditor = false
    @State private var newQuickReply = ""

    private var theme: AppTheme { AppTheme.shared }
    private var bind: Bindable<AppTheme> { Bindable(AppTheme.shared) }

    var body: some View {
        NavigationStack {
            Form {
                deviceSection
                connectionSection
                appearanceSection
                displaySection
                notificationsSection
                quickReplySection
                privacySection
                islandSection
                simSection
                callAudioSection
                dataSection
                diagnosticsSection
                unpairSection
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .animation(.smooth, value: model.liveActivityEnabled)
            .navigationTitle("Settings")
            .confirmationDialog("Unpair from the Android phone?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                Button("Unpair", role: .destructive) { model.unpair() }
            }
            .confirmationDialog("Delete every text, contact and note on this iPhone?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) { model.deleteLocalHistory() }
            }
            .sheet(isPresented: Binding(
                get: { backupURL != nil },
                set: { if !$0 { backupURL = nil } }
            )) {
                if let backupURL {
                    ShareSheet(url: backupURL)
                }
            }
            .sheet(isPresented: $showQuickReplyEditor) {
                QuickReplyEditor()
            }
        }
    }

    // MARK: Sections

    private var deviceSection: some View {
        Section {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(model.link == .linked ? AnyShapeStyle(AppTheme.shared.accentGradient) : AnyShapeStyle(Color.gray.gradient))
                        .frame(width: 56, height: 56)
                    Image(systemName: model.link == .linked ? "wifi" : "wifi.slash")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .contentTransition(.opacity)
                        .symbolEffect(.variableColor.iterative, isActive: model.link == .connecting)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.androidName ?? model.pairing?.androidName ?? String(localized: "Android phone"))
                        .font(.headline)
                    HStack(spacing: 5) {
                        PulseDot(color: model.link == .linked ? .green : .orange, active: model.link != .linked)
                        Text(statusText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let battery = model.battery {
                    VStack(spacing: 2) {
                        Image(systemName: model.charging ? "bolt.fill" : "battery.75")
                            .foregroundStyle(model.charging ? .green : (battery <= 20 ? .red : .secondary))
                        Text("\(battery)%")
                            .font(.caption.weight(.semibold))
                            .contentTransition(.numericText())
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var connectionSection: some View {
        Section("Connection") {
            LabeledContent("Status") { Text(statusText) }
            if let uptime = model.linkUptime {
                LabeledContent("Connected for") {
                    Text(duration(Int(uptime))).monospacedDigit()
                }
            }
            if let phone = model.androidName ?? model.pairing?.androidName {
                LabeledContent("Android phone") { Text(phone) }
            }
            if let battery = model.battery {
                LabeledContent("Android battery") {
                    Text("\(battery)%" + (model.charging ? " ⚡" : ""))
                        .contentTransition(.numericText())
                }
            }
            if !model.simSignals.isEmpty {
                LabeledContent("Signal") {
                    HStack(spacing: 8) {
                        ForEach(model.simSignals, id: \.slot) { sim in
                            HStack(spacing: 3) {
                                Text("\(sim.slot + 1)").font(.caption2.weight(.bold))
                                Image(systemName: "cellularbars", variableValue: Double(sim.level) / 4)
                            }
                        }
                    }
                }
            }
            Button {
                model.refreshNow()
            } label: {
                Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(model.link != .linked)
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: bind.mode) {
                ForEach(AppTheme.Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(AppTheme.accents) { accent in
                        Button {
                            AppTheme.shared.tap()
                            withAnimation(.spring(duration: 0.35, bounce: 0.45)) { AppTheme.shared.accentID = accent.id }
                        } label: {
                            Circle()
                                .fill(LinearGradient(colors: [accent.color, accent.second], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 32, height: 32)
                                .overlay {
                                    if AppTheme.shared.accentID == accent.id {
                                        Image(systemName: "checkmark")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                                .scaleEffect(AppTheme.shared.accentID == accent.id ? 1.18 : 1)
                                .shadow(color: accent.color.opacity(AppTheme.shared.accentID == accent.id ? 0.5 : 0), radius: 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
            .scrollClipDisabled()
            .sensoryFeedback(.selection, trigger: AppTheme.shared.accentID)
            Toggle("Aurora background", isOn: bind.auroraBackground)
            Toggle("Living animations", isOn: bind.livingAnimations)
            Toggle("Pure black in dark mode", isOn: bind.pureBlack)
            Picker("Card corners", selection: bind.cornerStyle) {
                ForEach(AppTheme.Radius.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private var displaySection: some View {
        Section {
            Picker("Message text size", selection: bind.textSize) {
                Text("Small").tag(0)
                Text("Normal").tag(1)
                Text("Large").tag(2)
            }
            .pickerStyle(.segmented)
            Toggle("Colorful contact avatars", isOn: bind.colorfulAvatars)
            Toggle("Show day dividers in chats", isOn: bind.showDayChips)
            Toggle("Haptics", isOn: bind.haptics)
        } header: {
            Text("Display")
        } footer: {
            Text("Haptics gives a small tap for codes, copies and link changes.")
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Quiet hours", isOn: Binding(
                get: { model.quietHoursEnabled },
                set: { model.setQuietHours(enabled: $0) }
            ))
            if model.quietHoursEnabled {
                Picker("From", selection: Binding(
                    get: { model.quietFrom },
                    set: { model.setQuietHours(enabled: model.quietHoursEnabled, from: $0) }
                )) {
                    ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                }
                Picker("To", selection: Binding(
                    get: { model.quietTo },
                    set: { model.setQuietHours(enabled: model.quietHoursEnabled, to: $0) }
                )) {
                    ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                }
            }
            Toggle("Chime when a code arrives", isOn: Binding(
                get: { model.codeChime }, set: { model.setCodeChime($0) }))
            Toggle("Tell me when the other phone drops off", isOn: Binding(
                get: { model.notifyOnLinkLost }, set: { model.setNotifyOnLinkLost($0) }))
            Toggle("Mark texts read while a chat is open", isOn: Binding(
                get: { model.autoReadOnOpen }, set: { model.setAutoReadOnOpen($0) }))
        } header: {
            Text("Notifications")
        } footer: {
            Text("Texts and codes still arrive during quiet hours; they are only kept silent. Codes are delivered as time-sensitive so they get through a Focus mode.")
        }
    }

    private var quickReplySection: some View {
        Section {
            ForEach(model.quickReplies, id: \.self) { reply in
                Text(reply)
            }
            .onDelete { offsets in
                var items = model.quickReplies
                items.remove(atOffsets: offsets)
                model.saveQuickReplies(items)
            }
            Button {
                showQuickReplyEditor = true
            } label: {
                Label("Edit quick replies", systemImage: "pencil")
            }
        } header: {
            Text("Quick replies")
        } footer: {
            Text("Shown above the keyboard while you type a message.")
        }
    }

    private var privacySection: some View {
        Section {
            Toggle("Lock with Face ID", isOn: bind.appLock)
            Toggle("Hide message text in notifications", isOn: bind.hidePreviews)
            Toggle("Copy verification codes automatically", isOn: bind.autoCopyCode)
            Picker("Hide code digits on the island", selection: Binding(
                get: { model.codeMask }, set: { model.setCodeMask($0) })) {
                Text("Show all").tag(0)
                Text("Last four").tag(1)
                Text("Hidden").tag(2)
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Face ID locks the app when you leave it. Copying a code only works while the app is open.")
        }
    }

    private var islandSection: some View {
        Section {
            Toggle("Show on Dynamic Island and Lock Screen", isOn: liveActivityBinding)
            if model.liveActivityEnabled {
                islandToggle("Android battery", "Battery", model.islandBattery)
                islandToggle("Signal of both SIMs", "Signal", model.islandSignal)
                islandToggle("Carrier names", "Carrier", model.islandCarrier)
                islandToggle("Android phone name", "Device", model.islandDevice)
                islandToggle("Calls", "Call", model.islandCall)
                islandToggle("Verification codes", "Code", model.islandCode)
                islandToggle("Unread counter", "Unread", model.islandUnread)
                islandToggle("Newest message ticker", "Ticker", model.islandTicker)
                islandToggle("Full text in the ticker", "UnreadCount", model.islandUnreadCount)
                islandToggle("Code ready badge", "Codes", model.islandCodes)
                islandToggle("Connected for timer", "Link", model.islandLink)
                islandToggle("Weak signal warning", "Quality", model.islandQuality)
                islandToggle("Scheduled texts", "Scheduled", model.islandScheduled)
            }
        } header: {
            Text("Dynamic Island")
        } footer: {
            if model.liveActivitiesAllowed {
                Text("Shows the Android battery, signal of both SIMs, calls, the latest code, unread texts and how long the link has been up. Only iPhone 14 Pro and later have a Dynamic Island; other iPhones show it on the Lock Screen. It starts when you open the app while the phones are linked.")
            } else {
                Text("Live Activities are turned off for TwinLine in iOS Settings.")
            }
        }
    }

    @ViewBuilder
    private var simSection: some View {
        if !model.sims.isEmpty {
            Section("SIM") {
                Picker("Default SIM", selection: simBinding) {
                    Text("Phone default").tag(-1)
                    ForEach(model.sims) { sim in
                        Text("\(sim.label) \(sim.carrier)").tag(sim.sub)
                    }
                }
            }
        }
    }

    private var callAudioSection: some View {
        Section {
            Toggle("Talk through the iPhone", isOn: Binding(
                get: { model.callAudioEnabled }, set: { model.setCallAudioEnabled($0) }))
            Toggle("Play my voice on the Android speaker", isOn: Binding(
                get: { model.androidSpeaker }, set: { model.setAndroidSpeaker($0) }))
                .disabled(!model.callAudioEnabled)
            LabeledContent("Call audio") { Text(model.audioStatus).font(.footnote) }
            Text(model.audioWhy).font(.caption).foregroundStyle(.secondary)
            Text(model.audioStats).font(.caption).foregroundStyle(.secondary)
            Text("Android: " + model.androidAudioInfo).font(.caption).foregroundStyle(.secondary)
        } header: {
            Text("Call audio")
        } footer: {
            Text("Needs the one-time call audio setup in the Android app (Wireless debugging). Your voice reaches the other person through the Android speaker and microphone, so keep the Android phone out of your bag during calls.")
        }
    }

    private var dataSection: some View {
        Section {
            Button {
                backupURL = model.writeBackup()
                if backupURL == nil {
                    model.errorMessage = String(localized: "The backup could not be written.")
                }
            } label: {
                Label("Export a backup", systemImage: "square.and.arrow.up")
            }
            Picker("Keep per chat", selection: Binding(
                get: { model.historyLimit }, set: { model.setHistoryLimit($0) })) {
                Text("Everything").tag(0)
                Text("500 texts").tag(500)
                Text("200 texts").tag(200)
                Text("100 texts").tag(100)
            }
            LabeledContent("Stored on this iPhone") {
                Text(byteCount(model.storeSize)).foregroundStyle(.secondary)
            }
            Button(role: .destructive) {
                confirmWipe = true
            } label: {
                Label("Delete local history", systemImage: "trash")
            }
        } header: {
            Text("Data")
        } footer: {
            Text("Starred texts are never trimmed. The backup is a JSON file you can keep in Files or send to yourself.")
        }
    }

    private var diagnosticsSection: some View {
        Section("Diagnostics") {
            LabeledContent("Last call event from Android") { Text(model.lastCallEvent).font(.footnote) }
            LabeledContent("Last iPhone call result") { Text(model.lastCallKitResult).font(.footnote) }
            LabeledContent("Link changes logged") { Text("\(model.linkLog.count)") }
            LabeledContent("Version") { Text("0.2.0") }
        }
    }

    private var unpairSection: some View {
        Section {
            Button("Unpair", role: .destructive) { confirmUnpair = true }
        }
    }

    // MARK: Helpers

    private func islandToggle(_ title: LocalizedStringKey, _ key: String, _ value: Bool) -> some View {
        Toggle(title, isOn: Binding(get: { value }, set: { model.setIsland(key, $0) }))
            .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var simBinding: Binding<Int> {
        Binding(get: { model.defaultSim }, set: { model.setDefaultSim($0) })
    }

    private var liveActivityBinding: Binding<Bool> {
        Binding(get: { model.liveActivityEnabled }, set: { model.setLiveActivityEnabled($0) })
    }

    private var statusText: LocalizedStringKey {
        switch model.link {
        case .linked: return "Linked"
        case .connecting: return "Connecting…"
        case .scanning, .idle: return "Out of reach"
        case .bluetoothOff: return "Bluetooth is off"
        case .unauthorized: return "Bluetooth not allowed"
        }
    }
}

/// Reorderable list of the one-tap replies.
struct QuickReplyEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var items: [String] = []
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Replies") {
                    ForEach(items, id: \.self) { item in
                        Text(item)
                    }
                    .onDelete { offsets in items.remove(atOffsets: offsets) }
                    .onMove { source, target in items.move(fromOffsets: source, toOffset: target) }
                }
                Section("Add") {
                    TextField("New reply", text: $draft)
                    Button("Add") {
                        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty, items.count < 8 else { return }
                        items.append(text)
                        draft = ""
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || items.count >= 8)
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("Quick replies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.saveQuickReplies(items)
                        dismiss()
                    }
                }
            }
            .onAppear { items = model.quickReplies }
        }
        .presentationCornerRadius(28)
    }
}

/// The system share sheet, used for the backup file.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
