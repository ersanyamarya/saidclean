import Foundation

protocol TranscriptHistory: Sendable {
    /// Adds the entry, or replaces the one with the same `id`. Called with the raw transcript before cleanup starts,
    /// and again with the result.
    func save(_ entry: HistoryEntry) async throws
}

struct HistoryEntry: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let rawTranscript: String
    var cleanedTranscript: String?
    var providerName: String?
    var workflowName: String?
    var workflowOutput: String?
    var didFallbackToRaw = false
    var errorMessage: String?

    static let cancelledMessage = "Cancelled"
}

struct NoHistory: TranscriptHistory {
    func save(_ entry: HistoryEntry) async throws {}
}
