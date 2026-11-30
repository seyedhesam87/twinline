import Foundation

struct Snapshot: Codable {
    var sms: [Sms] = []
    var contacts: [Contact] = []
    var sims: [Sim] = []
    var calls: [CallRecord] = []
    var notes: [Note] = []
    var linkLog: [LinkEvent] = []
    var scheduled: [ScheduledMessage] = []
    var blocked: [String] = []
    var quickReplies: [String] = []

    private enum CodingKeys: String, CodingKey {
        case sms, contacts, sims, calls, notes, linkLog, scheduled, blocked, quickReplies
    }

    init() {}

    init(sms: [Sms], contacts: [Contact], sims: [Sim], calls: [CallRecord]) {
        self.sms = sms
        self.contacts = contacts
        self.sims = sims
        self.calls = calls
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sms = try c.decodeIfPresent([Sms].self, forKey: .sms) ?? []
        contacts = try c.decodeIfPresent([Contact].self, forKey: .contacts) ?? []
        sims = try c.decodeIfPresent([Sim].self, forKey: .sims) ?? []
        calls = try c.decodeIfPresent([CallRecord].self, forKey: .calls) ?? []
        notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
        linkLog = try c.decodeIfPresent([LinkEvent].self, forKey: .linkLog) ?? []
        scheduled = try c.decodeIfPresent([ScheduledMessage].self, forKey: .scheduled) ?? []
        blocked = try c.decodeIfPresent([String].self, forKey: .blocked) ?? []
        quickReplies = try c.decodeIfPresent([String].self, forKey: .quickReplies) ?? []
    }
}

/// Keeps messages, contacts and call history in one JSON file on this iPhone only.
enum Persistence {
    private static let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("twinline.json")
    }()

    static var fileURL: URL { url }

    static func load() -> Snapshot {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return Snapshot() }
        return snapshot
    }

    static func save(_ snapshot: Snapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        // Readable after the first unlock, so background launches can still write.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// The whole store as pretty JSON, for the backup button in Settings.
    static func exportData() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(load())
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
