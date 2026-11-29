import Foundation

struct Snapshot: Codable {
    var sms: [Sms] = []
    var contacts: [Contact] = []
    var sims: [Sim] = []
    var calls: [CallRecord] = []
}

/// Keeps messages, contacts and call history in one JSON file on this iPhone only.
enum Persistence {
    private static let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("twinline.json")
    }()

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

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
