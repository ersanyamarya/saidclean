import Foundation
import Testing
@testable import DictationCore

struct HistoryStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "saidclean-\(UUID().uuidString)")
    private var file: URL { directory.appending(path: "history.json") }

    private func entry(_ text: String) -> HistoryEntry {
        HistoryEntry(id: UUID(), timestamp: .now, rawTranscript: text)
    }

    @Test func updatesTheSameEntryAndSurvivesARelaunch() async throws {
        var saved = entry("raw")
        let store = HistoryStore(directory: directory)
        try await store.save(saved)
        // As after a crash during cleanup: the raw text is already there.
        #expect(try await HistoryStore(directory: directory).entries() == [saved])
        #expect(saved.status == "Cleanup not finished")
        saved.cleanedTranscript = "Clean."
        try await store.save(saved)
        #expect(try await HistoryStore(directory: directory).entries() == [saved])
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func keepsOnlyTheNewestUpToTheLimit() async throws {
        let store = HistoryStore(directory: directory) { 50 }
        for number in 1...55 { try await store.save(entry("\(number)")) }
        let kept = try await store.entries()
        #expect(kept.count == 50)
        #expect(kept.first?.rawTranscript == "55")
    }

    @Test func clearingStaysClearedWhenAPendingDictationFinishes() async throws {
        let store = HistoryStore(directory: directory)
        let pending = entry("pending")
        try await store.save(pending)
        try await store.clear()
        try await store.save(pending)
        #expect(try await HistoryStore(directory: directory).entries().isEmpty)
    }

    @Test func movesAnUnreadableFileAsideAndClearRemovesIt() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        let store = HistoryStore(directory: directory)
        #expect(try await store.entries().isEmpty)
        func aside() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("history-unreadable-") }
        }
        #expect(try aside().count == 1)
        try await store.clear()
        #expect(try aside().isEmpty)
    }
}
