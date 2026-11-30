import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmUnpair = false

    private var theme: AppTheme { AppTheme.shared }
    private var bind: Bindable<AppTheme> { Bindable(AppTheme.shared) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: model.link == .linked ? "link" : "link.badge.plus")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(
                                (model.link == .linked ? AppTheme.shared.accent : Color.gray).gradient,
                                in: Circle()
                            )
                            .contentTransition(.symbolEffect(.replace))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.androidName ?? model.pairing?.androidName ?? String(localized: "Android phone"))
                                .font(.headline)
                            Text(statusText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let battery = model.battery {
                            Label("\(battery)%", systemImage: model.charging ? "battery.100.bolt" : "battery.75")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Connection") {
                    LabeledContent("Status") {
                        Text(statusText)
                    }
                    if let phone = model.androidName ?? model.pairing?.androidName {
                        LabeledContent("Android phone") {
                            Text(phone)
                        }
                    }
                    if let battery = model.battery {
                        LabeledContent("Android battery") {
                            Text("\(battery)%" + (model.charging ? " ⚡" : ""))
                                .contentTransition(.numericText())
                        }
                    }
                    Button("Sync now") { model.syncAll() }
                        .disabled(model.link != .linked)
                }

                Section("Appearance") {
                    Picker("Theme", selection: bind.mode) {
                        ForEach(AppTheme.Mode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    HStack(spacing: 12) {
                        ForEach(AppTheme.accents) { accent in
                            Button {
                                withAnimation(.spring(duration: 0.3, bounce: 0.4)) { AppTheme.shared.accentID = accent.id }
                            } label: {
                                Circle()
                                    .fill(accent.color.gradient)
                                    .frame(width: 30, height: 30)
                                    .overlay {
                                        if AppTheme.shared.accentID == accent.id {
                                            Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                        }
                                    }
                                    .scaleEffect(AppTheme.shared.accentID == accent.id ? 1.15 : 1)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .sensoryFeedback(.selection, trigger: AppTheme.shared.accentID)
                    Toggle("Pure black in dark mode", isOn: bind.pureBlack)
                }

                Section {
                    Picker("Message text size", selection: bind.textSize) {
                        Text("Small").tag(0)
                        Text("Normal").tag(1)
                        Text("Large").tag(2)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Colorful contact avatars", isOn: bind.colorfulAvatars)
                    Toggle("Show day dividers in chats", isOn: bind.showDayChips)
                } header: {
                    Text("Display")
                }

                Section {
                    notifyToggle("New message notifications", "Messages", model.notifyMessages)
                    notifyToggle("Missed calls", "Missed", model.notifyMissed)
                    notifyToggle("Android battery is low", "Battery", model.notifyBattery)
                    notifyToggle("Android phone left behind", "Away", model.notifyAway)
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Pull down on a message notification to reply, copy its code or mark it as read without opening the app. \"Left behind\" warns you when the Android phone has been out of reach for 90 seconds.")
                }

                Section {
                    NavigationLink {
                        TemplatesEditor()
                    } label: {
                        LabeledContent("Quick replies") { Text("\(model.templates.count)") }
                    }
                } header: {
                    Text("Messages")
                } footer: {
                    Text("Ready-made replies shown above the keyboard in a chat.")
                }

                Section {
                    Toggle("Lock with Face ID", isOn: bind.appLock)
                    Toggle("Hide message text in notifications", isOn: bind.hidePreviews)
                    Toggle("Copy verification codes automatically", isOn: bind.autoCopyCode)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Face ID locks the app when you leave it. Copying a code only works while the app is open.")
                }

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

                Section {
                    Toggle("Show on Dynamic Island and Lock Screen", isOn: liveActivityBinding)
                    if model.liveActivityEnabled {
                        islandToggle("Android battery", "Battery", model.islandBattery)
                        islandToggle("Signal of both SIMs", "Signal", model.islandSignal)
                        islandToggle("Carrier names", "Carrier", model.islandCarrier)
                        islandToggle("Android phone name", "Device", model.islandDevice)
                        islandToggle("Calls", "Call", model.islandCall)
                        islandToggle("Verification codes", "Code", model.islandCode)
                    }
                } header: {
                    Text("Dynamic Island")
                } footer: {
                    if model.liveActivitiesAllowed {
                        Text("Shows the Android battery, signal of both SIMs, calls and the latest code. Only iPhone 14 Pro and later have a Dynamic Island; other iPhones show it on the Lock Screen. It starts when you open the app while the phones are linked.")
                    } else {
                        Text("Live Activities are turned off for TwinLine in iOS Settings.")
                    }
                }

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

                Section("Diagnostics") {
                    LabeledContent("Last call event from Android") { Text(model.lastCallEvent).font(.footnote) }
                    LabeledContent("Last iPhone call result") { Text(model.lastCallKitResult).font(.footnote) }
                }

                Section {
                    Button("Unpair", role: .destructive) { confirmUnpair = true }
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .animation(.smooth, value: model.liveActivityEnabled)
            .navigationTitle("Settings")
            .confirmationDialog("Unpair from the Android phone?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                Button("Unpair", role: .destructive) { model.unpair() }
            }
        }
    }

    private func islandToggle(_ title: LocalizedStringKey, _ key: String, _ value: Bool) -> some View {
        Toggle(title, isOn: Binding(get: { value }, set: { model.setIsland(key, $0) }))
            .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func notifyToggle(_ title: LocalizedStringKey, _ key: String, _ value: Bool) -> some View {
        Toggle(title, isOn: Binding(get: { value }, set: { model.setNotify(key, $0) }))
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

struct TemplatesEditor: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ""

    var body: some View {
        List {
            Section {
                ForEach(model.templates, id: \.self) { Text($0) }
                    .onDelete { offsets in
                        var list = model.templates
                        list.remove(atOffsets: offsets)
                        withAnimation(.smooth) { model.setTemplates(list) }
                    }
                    .onMove { from, to in
                        var list = model.templates
                        list.move(fromOffsets: from, toOffset: to)
                        model.setTemplates(list)
                    }
            }
            Section {
                HStack {
                    TextField("New quick reply", text: $draft)
                    Button {
                        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        withAnimation(.smooth) { model.setTemplates(model.templates + [t]) }
                        draft = ""
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { AppBackground() }
        .navigationTitle("Quick replies")
        .toolbar { EditButton() }
    }
}
