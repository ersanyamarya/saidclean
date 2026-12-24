import Foundation

extension Notification.Name {
    static let historyChanged = Notification.Name("com.sanyamarya.saidclean.historyChanged")
}

/// The rolling history, newest first, in one JSON file that only the user can read.
actor HistoryStore: TranscriptHistory {
    static let limitRange = 50...100
    static let defaultLimit = 100

    private let file: URL
    private let limit: @Sendable () -> Int
    private var loaded: [HistoryEntry]?
    /// A dictation still being cleaned must not bring back what the user just cleared.
    private var cleared: Set<UUID> = []

    init(
        directory: URL = .applicationSupportDirectory.appending(path: "com.sanyamarya.saidclean"),
        limit: @escaping @Sendable () -> Int = { HistoryStore.defaultLimit }
    ) {
        file = directory.appending(path: "history.json")
        self.limit = limit
    }

    func entries() throws -> [HistoryEntry] {
        if let loaded { return loaded }
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            loaded = []
            return []
        }
        // A file that cannot be decoded is kept for the user rather than overwritten.
        guard let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) else {
            let aside = file.deletingLastPathComponent().appending(path: "history-unreadable-\(UUID().uuidString).json")
            try FileManager.default.moveItem(at: file, to: aside)
            loaded = []
            return []
        }
        loaded = decoded
        return decoded
    }

    func save(_ entry: HistoryEntry) throws {
        guard !cleared.contains(entry.id) else { return }
        var all = try entries()
        if let index = all.firstIndex(where: { $0.id == entry.id }) {
            all[index] = entry
        } else {
            all.insert(entry, at: 0)
        }
        try write(all)
    }

    /// Applies a lower limit at once.
    func trim() throws {
        try write(entries())
    }

    /// Also removes files that were moved aside, since they hold transcripts too.
    func clear() throws {
        cleared.formUnion(try entries().map(\.id))
        let directory = file.deletingLastPathComponent()
        let others = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in others where url.lastPathComponent.hasPrefix("history-unreadable-") {
            try FileManager.default.removeItem(at: url)
        }
        try write([])
    }

    private func write(_ entries: [HistoryEntry]) throws {
        let limit = min(max(limit(), Self.limitRange.lowerBound), Self.limitRange.upperBound)
        let kept = Array(entries.prefix(limit))
        let manager = FileManager.default
        let directory = file.deletingLastPathComponent()
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try JSONEncoder().encode(kept).write(to: file, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        loaded = kept
        NotificationCenter.default.post(name: .historyChanged, object: nil)
    }
}
