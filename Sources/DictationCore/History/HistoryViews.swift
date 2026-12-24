import AppKit
import SwiftUI

/// What the views show of the store.
@MainActor
@Observable
final class HistoryModel {
    private(set) var entries: [HistoryEntry] = []
    private(set) var errorMessage: String?
    @ObservationIgnored let store: HistoryStore
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init(store: HistoryStore) {
        self.store = store
        observer = NotificationCenter.default.addObserver(forName: .historyChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.reload() }
            }
        }
        Task { await reload() }
    }

    func reload() async {
        await run { _ in }
    }

    func clear() {
        Task { await run { try await $0.clear() } }
    }

    func trim() {
        Task { await run { try await $0.trim() } }
    }

    private func run(_ action: (HistoryStore) async throws -> Void) async {
        do {
            try await action(store)
            entries = try await store.entries()
            errorMessage = nil
        } catch {
            errorMessage = "History could not be read or saved."
        }
    }
}

extension HistoryEntry {
    var status: String {
        if errorMessage == Self.cancelledMessage { return "Cancelled" }
        if workflowName != nil, workflowOutput == nil, errorMessage != nil { return "Workflow failed" }
        if didFallbackToRaw { return "Used raw transcript" }
        if errorMessage != nil { return "Error" }
        if cleanedTranscript == nil { return "Cleanup not finished" }
        return "Cleaned"
    }

    var bestText: String { workflowOutput ?? cleanedTranscript ?? rawTranscript }
}

private struct CopyButton: View {
    let label: String
    let text: String

    var body: some View {
        Button {
            _ = SystemPasteboard().write(text)
        } label: {
            Image(systemName: "doc.on.doc")
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct HistoryTab: View {
    let history: HistoryModel
    @AppStorage(SettingsKeys.historyLimit) private var limit = HistoryStore.defaultLimit
    @State private var confirmsClear = false

    var body: some View {
        VStack(spacing: 0) {
            if history.entries.isEmpty {
                ContentUnavailableView("No dictations yet", systemImage: "text.quote")
                    .frame(maxHeight: .infinity)
            } else {
                List(history.entries) { HistoryRow(entry: $0) }
            }
            if let error = history.errorMessage {
                Text(error).foregroundStyle(.orange)
            }
            HStack {
                Stepper("Keep the last \(limit)", value: $limit, in: HistoryStore.limitRange, step: 10)
                Spacer()
                Button("Clear History…", role: .destructive) { confirmsClear = true }
                    .disabled(history.entries.isEmpty)
            }
            .padding(12)
        }
        .onChange(of: limit) { history.trim() }
        .confirmationDialog("Delete all history?", isPresented: $confirmsClear) {
            Button("Delete All", role: .destructive) { history.clear() }
        } message: {
            Text("This cannot be undone.")
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text([entry.timestamp.formatted(date: .abbreviated, time: .shortened), entry.providerName, entry.status]
                .compactMap(\.self).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 12) {
                column("Raw", text: entry.rawTranscript)
                column("Cleaned", text: entry.cleanedTranscript)
            }
            if let name = entry.workflowName, let output = entry.workflowOutput {
                column(name, text: output)
            }
            if let message = entry.errorMessage {
                Text(message).font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
    }

    private func column(_ title: String, text: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.bold())
                if let text { CopyButton(label: "Copy \(title.lowercased()) text", text: text) }
            }
            Text(text ?? "—").textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The menu bar popover.
struct MenuPanel: View {
    let dictation: DictationController
    let history: HistoryModel
    let shortcut: String
    let openSettings: () -> Void
    @AppStorage(SettingsKeys.provider) private var provider = ProviderKind.onDevice
    @AppStorage(SettingsKeys.workflows) private var workflows = Data()
    @AppStorage(SettingsKeys.workflowMode) private var mode = ""

    private var status: String {
        switch dictation.state {
        case .listening: "Listening…"
        case .processing: "Processing…"
        case let .error(message, _): message
        case .idle, .finished: "Ready. Press \(shortcut) to dictate."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(status).font(.headline).fixedSize(horizontal: false, vertical: true)
            Picker("Provider", selection: $provider) {
                ForEach(ProviderKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Mode", selection: $mode) {
                Text("Off").tag("")
                ForEach(Workflow.decode(workflows)) { Text($0.name).tag($0.id.uuidString) }
            }
            Divider()
            if history.entries.isEmpty {
                Text("No dictations yet").foregroundStyle(.secondary)
            }
            ForEach(history.entries.prefix(5)) { entry in
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.bestText).lineLimit(2)
                    Spacer()
                    CopyButton(label: "Copy", text: entry.bestText)
                }
            }
            Divider()
            HStack {
                Button("Settings…", action: openSettings).keyboardShortcut(",")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}
