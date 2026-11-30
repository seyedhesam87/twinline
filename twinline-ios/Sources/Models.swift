import Foundation

struct Sms: Codable, Identifiable, Hashable {
    var id: String
    var addr: String
    var name: String?
    var body: String
    /// Epoch milliseconds.
    var ts: Int64
    var incoming: Bool
    var sub: Int
    var otp: String?

    var date: Date { Date(timeIntervalSince1970: Double(ts) / 1000) }
}

struct Contact: Codable, Identifiable, Hashable {
    var id: Int64
    var name: String
    var nums: [String]
}

struct Sim: Codable, Identifiable, Hashable {
    var sub: Int
    var slot: Int
    var label: String
    var carrier: String

    var id: Int { sub }
}

struct CallRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var number: String
    var name: String?
    var ts: Int64
    var incoming: Bool
    var missed: Bool

    var date: Date { Date(timeIntervalSince1970: Double(ts) / 1000) }
}

struct Conversation: Identifiable {
    let id: String
    let addr: String
    let title: String
    let messages: [Sms]

    var last: Sms { messages[messages.count - 1] }
}

// MARK: JSON from the Android app

extension Sms {
    init?(json: [String: Any]) {
        guard let addr = json["addr"] as? String,
              let body = json["body"] as? String
        else { return nil }
        self.init(
            id: (json["id"] as? String) ?? UUID().uuidString,
            addr: addr,
            name: json["name"] as? String,
            body: body,
            ts: (json["ts"] as? NSNumber)?.int64Value ?? Int64(Date().timeIntervalSince1970 * 1000),
            incoming: (json["dir"] as? String) != "out",
            sub: (json["sub"] as? NSNumber)?.intValue ?? -1,
            otp: json["otp"] as? String
        )
    }
}

extension Contact {
    init?(json: [String: Any]) {
        guard let id = (json["id"] as? NSNumber)?.int64Value,
              let name = json["name"] as? String
        else { return nil }
        let nums = (json["nums"] as? [Any])?.compactMap { $0 as? String } ?? []
        guard !nums.isEmpty else { return nil }
        self.init(id: id, name: name, nums: nums)
    }
}

extension Sim {
    init?(json: [String: Any]) {
        guard let sub = (json["sub"] as? NSNumber)?.intValue else { return nil }
        let slot = (json["slot"] as? NSNumber)?.intValue ?? 0
        self.init(
            sub: sub,
            slot: slot,
            label: (json["label"] as? String) ?? "SIM \(slot + 1)",
            carrier: (json["carrier"] as? String) ?? ""
        )
    }
}
