import Foundation

struct LogEntry: Codable, Identifiable {
    let id: UUID
    let date: Date
    let requestID: String?
    let event: String
    let message: String
}

enum ActivityLog {
    private static let key = "activityLogV2"
    private static let lock = NSLock()

    static func append(_ event: String, requestID: String? = nil, message: String = "") {
        lock.lock()
        defer { lock.unlock() }
        guard let shared = UserDefaults(suiteName: PrototypeConfig.appGroup) else { return }
        shared.synchronize()
        var entries = (shared.data(forKey: key).flatMap { try? JSONDecoder().decode([LogEntry].self, from: $0) }) ?? []
        entries.insert(LogEntry(id: UUID(), date: Date(), requestID: requestID, event: event, message: message), at: 0)
        shared.set(try? JSONEncoder().encode(Array(entries.prefix(PrototypeConfig.logMax))), forKey: key)
        shared.synchronize()
    }

    static func entries() -> [LogEntry] {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.synchronize()
        guard let data = shared?.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([LogEntry].self, from: data)) ?? []
    }

    static func clear() {
        UserDefaults(suiteName: PrototypeConfig.appGroup)?.removeObject(forKey: key)
    }
}
