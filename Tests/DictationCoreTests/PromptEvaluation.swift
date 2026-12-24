import Foundation
import Testing
@testable import DictationCore

/// Scores cleanup prompts against docs/prompts/dataset.jsonl with Apple's on-device model. Skipped unless asked for:
///   PROMPT_EVAL=dev swift test --filter PromptEvaluation
/// PROMPT_EVAL is dev, test or all. PROMPT_FILES picks prompts (comma separated names).
/// Every reply is written to build/prompt-eval-<split>.jsonl.
struct PromptEvaluation {
    private struct Case: Decodable {
        let id, category, split, input, expected: String
    }

    private struct Result: Encodable {
        let prompt, id, category, input, expected, output: String
        let exact, sameWords, sameList, sameQuotes, accepted: Bool
        let seconds: Double
    }

    private static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardized

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PROMPT_EVAL"] != nil))
    func scorePrompts() async throws {
        let environment = ProcessInfo.processInfo.environment
        let split = environment["PROMPT_EVAL"] ?? "dev"
        try #require(OnDeviceProcessor.status == .available, "\(OnDeviceProcessor.status.explanation)")

        let folder = Self.root.appending(path: "docs/prompts")
        let cases = try String(contentsOf: folder.appending(path: "dataset.jsonl"), encoding: .utf8)
            .split(separator: "\n")
            .map { try JSONDecoder().decode(Case.self, from: Data($0.utf8)) }
            .filter { split == "all" || $0.split == split }

        var prompts = [("cleanup-v1", folder.appending(path: "cleanup-v1.txt"))]
        prompts += try FileManager.default
            .contentsOfDirectory(at: folder.appending(path: "candidates"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "txt" }
            .map { ($0.deletingPathExtension().lastPathComponent, $0) }
            .sorted { $0.0 < $1.0 }
        if let chosen = environment["PROMPT_FILES"]?.split(separator: ",").map(String.init) {
            prompts = prompts.filter { chosen.contains($0.0) }
        }

        let processor = OnDeviceProcessor()
        var lines: [String] = []
        print("prompt | n | exact | words | list | quotes | rejected by guard | mean s")
        for (name, url) in prompts {
            let prompt = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            var results: [Result] = []
            for item in cases {
                let start = Date()
                let output: String
                do {
                    output = try await processor.clean(rawTranscript: item.input, systemPrompt: prompt, timeout: 30)
                } catch {
                    output = "ERROR: \((error as? CleanupError)?.message ?? "failed")"
                }
                results.append(Result(
                    prompt: name, id: item.id, category: item.category, input: item.input, expected: item.expected,
                    output: output,
                    exact: Self.normal(output) == Self.normal(item.expected),
                    sameWords: Self.words(output) == Self.words(item.expected),
                    sameList: Self.listLines(output) == Self.listLines(item.expected),
                    sameQuotes: Self.quoted(output) == Self.quoted(item.expected),
                    accepted: CleanupPrompt.isEdit(output, of: item.input),
                    seconds: Date().timeIntervalSince(start)))
            }
            let count = results.count
            func total(_ key: KeyPath<Result, Bool>) -> Int { results.filter { $0[keyPath: key] }.count }
            let mean = results.map(\.seconds).reduce(0, +) / Double(max(count, 1))
            print("\(name) | \(count) | \(total(\.exact)) | \(total(\.sameWords)) | \(total(\.sameList)) | "
                + "\(total(\.sameQuotes)) | \(count - total(\.accepted)) | \(String(format: "%.2f", mean))")
            lines += try results.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        }

        let build = Self.root.appending(path: "build")
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        try lines.joined(separator: "\n")
            .write(to: build.appending(path: "prompt-eval-\(split).jsonl"), atomically: true, encoding: .utf8)
    }

    /// Curly quotes count as straight ones, and spacing inside a line does not matter.
    private static func normal(_ text: String) -> String {
        text.replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "’", with: "'")
            .split(separator: "\n")
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The words said, without list numbers, punctuation or capitals.
    private static func words(_ text: String) -> [String] {
        normal(text).split(separator: "\n")
            .map { $0.replacing(/^\d+[.)]\s/, with: "") }
            .joined(separator: " ")
            .lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    private static func listLines(_ text: String) -> Int {
        normal(text).split(separator: "\n").filter { $0.prefixMatch(of: /\d+[.)]\s/) != nil }.count
    }

    /// What is inside double quotes, ignoring capitals and punctuation.
    private static func quoted(_ text: String) -> [String] {
        normal(text).matches(of: /"([^"]*)"/).map { words(String($0.1)).joined(separator: " ") }
    }
}
