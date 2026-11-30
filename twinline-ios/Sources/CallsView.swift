import SwiftUI

struct CallsView: View {
    @Environment(AppModel.self) private var model
    @State private var showDialer = false

    var body: some View {
        NavigationStack {
            Group {
                if model.calls.isEmpty {
                    ContentUnavailableView(
                        "No calls yet",
                        systemImage: "phone",
                        description: Text("Calls on the other phone show up here.")
                    )
                } else {
                    List(model.calls) { call in
                        CallRow(call: call)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .animation(.smooth, value: model.calls.map(\.id))
                }
            }
            .animation(.smooth, value: model.calls.isEmpty)
            .navigationTitle("Calls")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showDialer = true } label: {
                        Image(systemName: "circle.grid.3x3.fill")
                    }
                }
            }
            .sheet(isPresented: $showDialer) {
                DialerView()
            }
        }
    }
}

struct CallRow: View {
    @Environment(AppModel.self) private var model
    let call: CallRecord

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(call.missed ? Color.red : Color.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(call.missed ? Color.red : Color.primary)
                Text(shortDate(call.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !call.number.isEmpty {
                Button { model.dial(call.number) } label: {
                    Image(systemName: "phone.fill")
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var title: String {
        if let name = call.name, !name.isEmpty { return name }
        if !call.number.isEmpty { return call.number }
        return String(localized: "Unknown")
    }

    private var icon: String {
        if call.missed || call.incoming { return "phone.arrow.down.left" }
        return "phone.arrow.up.right"
    }
}

struct DialerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var number = ""

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Button { number.append("+") } label: {
                    Text("+").font(.title2).frame(width: 44, height: 44)
                }
                Text(number.isEmpty ? " " : number)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: number)
                    .font(.system(size: 34, weight: .light, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                Button { if !number.isEmpty { number.removeLast() } } label: {
                    Image(systemName: "delete.left").font(.title3).frame(width: 44, height: 44)
                }
                .opacity(number.isEmpty ? 0 : 1)
            }
            .padding(.horizontal)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 14) {
                ForEach(keys, id: \.self) { key in
                    Button { number.append(key) } label: {
                        Text(key)
                            .font(.title.weight(.medium))
                            .frame(width: 72, height: 72)
                            .liquidGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(KeyPressStyle())
                    .sensoryFeedback(.impact(weight: .light), trigger: number)
                }
            }
            .padding(.horizontal, 40)

            Button {
                model.dial(number)
                dismiss()
            } label: {
                Image(systemName: "phone.fill")
                    .font(.title)
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(Color.green.gradient, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: .green.opacity(0.4), radius: 10, y: 4)
            }
            .buttonStyle(KeyPressStyle())
            .disabled(number.isEmpty)
            .opacity(number.isEmpty ? 0.4 : 1)
            .scaleEffect(number.isEmpty ? 0.92 : 1)
            .animation(.spring(duration: 0.35, bounce: 0.3), value: number.isEmpty)

            Spacer(minLength: 0)
        }
        .padding(.top, 24)
    }
}

/// Quick shrink-and-spring feedback for dialer keys.
struct KeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}
