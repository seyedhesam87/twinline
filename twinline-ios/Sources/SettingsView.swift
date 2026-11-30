import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmUnpair = false

    var body: some View {
        NavigationStack {
            Form {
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
