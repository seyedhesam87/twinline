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
                } header: {
                    Text("Dynamic Island")
                } footer: {
                    if model.liveActivitiesAllowed {
                        Text("Shows the Android battery, signal of both SIMs, calls and the latest code. Only iPhone 14 Pro and later have a Dynamic Island; other iPhones show it on the Lock Screen. It starts when you open the app while the phones are linked.")
                    } else {
                        Text("Live Activities are turned off for TwinLine in iOS Settings.")
                    }
                }

                Section("Diagnostics") {
                    LabeledContent("Last call event from Android") { Text(model.lastCallEvent).font(.footnote) }
                    LabeledContent("Last iPhone call result") { Text(model.lastCallKitResult).font(.footnote) }
                }

                Section {
                    Text("Call audio stays on the other phone. To talk, connect a Bluetooth headset to the Android phone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button("Unpair", role: .destructive) { confirmUnpair = true }
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Unpair from the Android phone?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                Button("Unpair", role: .destructive) { model.unpair() }
            }
        }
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
