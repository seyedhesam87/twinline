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
    /// The user marked this text (a star in the thread).
    var starred: Bool = false
    /// The user archived the conversation this text belongs to.
    var archived: Bool = false
    /// The user read it (or the thread was opened while it was on screen).
    var read: Bool = true

    var date: Date { Date(timeIntervalSince1970: Double(ts) / 1000) }

    private enum CodingKeys: String, CodingKey {
        case id, addr, name, body, ts, incoming, sub, otp, starred, archived, read
    }

    init(id: String, addr: String, name: String?, body: String, ts: Int64, incoming: Bool, sub: Int, otp: String?, starred: Bool = false, archived: Bool = false, read: Bool = true) {
        self.id = id
        self.addr = addr
        self.name = name
        self.body = body
        self.ts = ts
        self.incoming = incoming
        self.sub = sub
        self.otp = otp
        self.starred = starred
        self.archived = archived
        self.read = read
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        addr = try c.decode(String.self, forKey: .addr)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        body = try c.decode(String.self, forKey: .body)
        ts = try c.decode(Int64.self, forKey: .ts)
        incoming = try c.decode(Bool.self, forKey: .incoming)
        sub = try c.decode(Int.self, forKey: .sub)
        otp = try c.decodeIfPresent(String.self, forKey: .otp)
        starred = try c.decodeIfPresent(Bool.self, forKey: .starred) ?? false
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        read = try c.decodeIfPresent(Bool.self, forKey: .read) ?? true
    }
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
    /// Seconds the call lasted, when the Android phone told us.
    var seconds: Int?

    var date: Date { Date(timeIntervalSince1970: Double(ts) / 1000) }
}

/// A short private note the user keeps on a person or number, kept on this iPhone only.
struct Note: Codable, Identifiable, Hashable {
    var id = UUID()
    var key: String
    var title: String
    var body: String
    var updated: Date
}

/// One line in the link journal: when the phones connected, dropped or reconnected.
struct LinkEvent: Codable, Identifiable, Hashable {
    var id = UUID()
    var date: Date
    var kind: String
    var detail: String?
}

/// A text that is waiting to go out on a date and time.
struct ScheduledMessage: Codable, Identifiable, Hashable {
    var id = UUID()
    var addr: String
    var body: String
    var sub: Int
    var due: Date
}

struct Conversation: Identifiable {
    let id: String
    let addr: String
    let title: String
    let messages: [Sms]

    var last: Sms { messages[messages.count - 1] }
    var unread: Int { messages.filter { $0.incoming && !$0.read }.count }
    var starred: Bool { messages.contains(where: \.starred) }
    var archived: Bool { last.archived }
    var hasCode: Bool { last.otp != nil }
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
            otp: json["otp"] as? String,
            read: (json["dir"] as? String) == "out"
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
