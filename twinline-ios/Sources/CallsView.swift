import SwiftUI

struct CallsView: View {
    @Environment(AppModel.self) private var model
    @State private var showDialer = false
    @State private var filter = Filter.all

    private enum Filter: String, CaseIterable, Identifiable {
        case all, missed, incoming, outgoing
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .all: return "All"
            case .missed: return "Missed"
            case .incoming: return "Incoming"
            case .outgoing: return "Outgoing"
            }
        }
    }

    private var shown: [CallRecord] {
        switch filter {
        case .all: return model.calls
        case .missed: return model.calls.filter(\.missed)
        case .incoming: return model.calls.filter { $0.incoming && !$0.missed }
        case .outgoing: return model.calls.filter { !$0.incoming }
        }
    }

    private struct DayGroup: Identifiable {
        let day: Date
        let items: [CallRecord]
        var id: Date { day }
    }

    private var days: [DayGroup] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: shown) { cal.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { DayGroup(day: $0, items: (groups[$0] ?? []).sorted { $0.ts > $1.ts }) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.calls.isEmpty {
                    EmptyState(
                        icon: "phone.fill",
                        title: "No calls yet",
                        text: "Calls on the other phone show up here."
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Filter.allCases) { item in
                                        Button {
                                            AppTheme.shared.selection()
                                            withAnimation(.spring(duration: 0.35, bounce: 0.3)) { filter = item }
                                        } label: {
                                            Chip(text: title(item), selected: filter == item, tint: item == .missed ? .red : nil)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .scrollClipDisabled()
                            .padding(.bottom, 4)

                            if shown.isEmpty {
                                ContentUnavailableView(String(localized: "No calls here"), systemImage: "phone.badge.checkmark", description: Text("Try another filter."))
                                    .padding(.top, 40)
                            }
                            ForEach(days) { group in
                                SectionLabel(text: dayTitle(group.day), trailing: "\(group.items.count)")
                                ForEach(group.items) { call in
                                    CallRow(call: call)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                    .animation(.smooth, value: shown.map(\.id))
                }
            }
            .background { AppBackground() }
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

    private func title(_ item: Filter) -> String {
        switch item {
        case .all: return String(localized: "All")
        case .missed: return String(localized: "Missed")
        case .incoming: return String(localized: "Incoming")
        case .outgoing: return String(localized: "Outgoing")
        }
    }
}

struct CallRow: View {
    @Environment(AppModel.self) private var model
    let call: CallRecord

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.15))
                    .frame(width: 42, height: 42)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .contentTransition(.opacity)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(call.missed ? Color.red : Color.primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(kind)
                    Text("·")
                    Text(call.date.formatted(date: .omitted, time: .shortened))
                    if let seconds = call.seconds, seconds > 0 {
                        Text("·")
                        Text(duration(seconds))
                            .monospacedDigit()
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                if showsNumber {
                    Text(call.number)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
            if !call.number.isEmpty {
                RoundAction(icon: "message.fill") {
                    model.pendingOpenThread = call.number
                    AppTheme.shared.tap()
                }
                RoundAction(icon: "phone.fill", filled: true) { model.dial(call.number) }
            }
        }
        .rowCard()
    }

    private var showsNumber: Bool {
        if let name = call.name, !name.isEmpty { return !call.number.isEmpty }
        return false
    }

    private var title: String {
        if let name = call.name, !name.isEmpty { return name }
        if !call.number.isEmpty { return call.number }
        return String(localized: "Unknown")
    }

    private var kind: LocalizedStringKey {
        if call.missed { return "Missed" }
        return call.incoming ? "Incoming" : "Outgoing"
    }

    private var tint: Color {
        if call.missed { return .red }
        return call.incoming ? AppTheme.shared.accent : .secondary
    }

    private var icon: String {
        if call.missed { return "phone.arrow.down.left" }
        return call.incoming ? "phone.arrow.down.left" : "phone.arrow.up.right"
    }
}

struct DialerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var number = ""

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]

    private var match: Contact? {
        let digits = AppModel.cleanNumber(number)
        guard digits.count >= 4 else { return nil }
        return model.contacts.first { $0.nums.contains { AppModel.cleanNumber($0).contains(digits) } }
    }

    var body: some View {
        VStack(spacing: 14) {
            if let match {
                HStack(spacing: 8) {
                    Avatar(text: match.name, size: 30)
                    Text(match.name).font(.subheadline.weight(.semibold))
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            HStack {
                Button { number.append("+") } label: {
                    Text("+").font(.title2).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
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
                .buttonStyle(.plain)
                .opacity(number.isEmpty ? 0 : 1)
            }
            .padding(.horizontal)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 14) {
                ForEach(keys, id: \.self) { key in
                    Button {
                        AppTheme.shared.tap()
                        number.append(key)
                    } label: {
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

            HStack(spacing: 28) {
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

                if !number.isEmpty {
                    Button {
                        AppTheme.shared.tap()
                        model.pendingOpenThread = number
                        dismiss()
                    } label: {
                        Image(systemName: "message.fill")
                            .font(.title3)
                            .foregroundStyle(AppTheme.shared.accent)
                            .frame(width: 56, height: 56)
                            .background(AppTheme.shared.accent.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(KeyPressStyle())
                    .transition(.scale.combined(with: .opacity))
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 24)
        .background { AppBackground() }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(30)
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
