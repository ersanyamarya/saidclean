import SwiftUI

struct ProviderTab: View {
    let settings: ProviderSettings
    @AppStorage(SettingsKeys.provider) private var kind = ProviderKind.onDevice
    @AppStorage(SettingsKeys.cleanupTimeout) private var timeout = CleanupRunner.defaultTimeout
    @State private var test = TestState.idle

    private enum TestState: Equatable {
        case idle, running
        case passed(String)
        case failed(String)
    }

    var body: some View {
        Form {
            Section {
                Picker("Provider", selection: $kind) {
                    ForEach(ProviderKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            if kind == .onDevice {
                OnDeviceSection()
            } else if kind == .ollama {
                OllamaSection(catalog: settings.catalog)
            } else {
                // A new identity per provider, so fields and key status never carry over.
                ServerSection(kind: kind, keychain: settings.keychain, catalog: settings.catalog).id(kind)
            }
            Section {
                LabeledContent("Timeout: \(Int(timeout)) s") {
                    Slider(value: $timeout, in: CleanupRunner.timeoutRange, step: 1)
                        .accessibilityLabel("Cleanup timeout in seconds")
                }
                HStack {
                    Button("Test Connection") { runTest() }
                        .disabled(test == .running)
                    Spacer()
                    result
                }
            } footer: {
                Text("If cleanup takes longer than this, your words are pasted as spoken.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: kind) { test = .idle }
    }

    @ViewBuilder private var result: some View {
        switch test {
        case .idle: EmptyView()
        case .running: ProgressView().controlSize(.small)
        case let .passed(message): Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case let .failed(message): Label(message, systemImage: "xmark.circle.fill").foregroundStyle(.orange)
        }
    }

    private func runTest() {
        test = .running
        let tested = kind
        Task {
            let start = ContinuousClock.now
            let outcome = await CleanupRunner(configuration: settings.configuration)
                .clean("um this is a a connection test")
            let seconds = (ContinuousClock.now - start) / .seconds(1)
            guard tested == kind else { return }
            test = switch outcome {
            case .cleaned: .passed("Works, \(seconds.formatted(.number.precision(.fractionLength(1)))) s")
            case let .usedRaw(failure, _): .failed(failure.message)
            case .skipped: .failed("No cleanup is set up.")
            }
        }
    }
}

struct OnDeviceSection: View {
    var header = "On-device (Apple Intelligence)"
    @State private var status = OnDeviceProcessor.status

    var body: some View {
        Section(header) {
            Label(status.explanation,
                  systemImage: status == .available ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(status == .available ? .green : .orange)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = OnDeviceProcessor.status
        }
    }
}

private struct ServerSection: View {
    let kind: ProviderKind
    let keychain: KeychainStore
    let catalog: ModelCatalog
    @State private var models: [String] = []
    @State private var modelNote: String?
    @State private var isFetching = false
    @AppStorage private var baseURL: String
    @AppStorage private var model: String
    @State private var newKey = ""
    @State private var hasKey = false
    @State private var keyError: String?

    init(kind: ProviderKind, keychain: KeychainStore, catalog: ModelCatalog) {
        self.kind = kind
        self.keychain = keychain
        self.catalog = catalog
        _baseURL = AppStorage(wrappedValue: kind.defaultBaseURL, kind.baseURLKey)
        _model = AppStorage(wrappedValue: kind.defaultModel, kind.modelKey)
    }

    var body: some View {
        Section {
            TextField("Base URL", text: $baseURL)
            TextField("Model", text: $model, prompt: Text("Model name"))
            HStack {
                Button("Find Models", action: findModels).disabled(isFetching)
                if isFetching { ProgressView().controlSize(.small) }
                Spacer()
                if !models.isEmpty {
                    Menu("Choose (\(models.count))") {
                        ForEach(models, id: \.self) { name in Button(name) { model = name } }
                    }
                    .fixedSize()
                }
            }
            if let modelNote {
                Text(modelNote).foregroundStyle(.orange)
            }
            HStack {
                SecureField(hasKey ? "Replace API key" : "API key", text: $newKey)
                    .onSubmit(save)
                Button("Save", action: save).disabled(newKey.isEmpty)
            }
            if hasKey {
                HStack {
                    Label("Key saved in Keychain", systemImage: "key.fill")
                    Spacer()
                    Button("Remove") { change { try keychain.delete(provider: kind.rawValue) } }
                }
            }
            if let keyError {
                Text(keyError).foregroundStyle(.orange)
            }
        } footer: {
            Text("Your transcript and cleanup prompt are sent to this server."
                 + (kind == .openAICompatible ? " Local servers need no key, e.g. http://localhost:11434." : ""))
                .foregroundStyle(.secondary)
        }
        .onAppear { change {} }
        .onChange(of: baseURL) { models = [] }
    }

    private func findModels() {
        isFetching = true
        modelNote = nil
        let asked = baseURL
        Task {
            defer { isFetching = false }
            do {
                let found = try await catalog.models(for: kind, baseURL: asked)
                guard asked == baseURL else { return }
                models = found
                if found.isEmpty { modelNote = "The server has no models. With Ollama, run: ollama pull <model>" }
                if model.isEmpty, found.count == 1 { model = found[0] }
            } catch {
                models = []
                modelNote = error.localizedDescription
            }
        }
    }

    private func save() {
        guard !newKey.isEmpty else { return }
        change {
            let url = try ProviderURL.endpoint(baseURL, "")
            try keychain.save(try APIKey(newKey, for: url), provider: kind.rawValue)
            newKey = ""
        }
    }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            hasKey = try keychain.hasKey(provider: kind.rawValue)
            keyError = nil
        } catch {
            keyError = error.localizedDescription
        }
    }
}

/// Looks for the server as soon as it is shown, so there is nothing to type in the usual case.
private struct OllamaSection: View {
    let catalog: ModelCatalog
    @AppStorage(ProviderKind.ollama.baseURLKey) private var baseURL = ProviderKind.ollama.defaultBaseURL
    @AppStorage(ProviderKind.ollama.modelKey) private var model = ""
    @State private var detection = Detection.looking

    private enum Detection: Equatable {
        case looking
        case found([String])
        case missing(String)
    }

    var body: some View {
        Section {
            HStack {
                status
                Spacer()
                Button("Detect Again") { Task { await detect() } }
                    .disabled(detection == .looking)
            }
            if case let .found(models) = detection, !models.isEmpty {
                Picker("Model", selection: $model) {
                    ForEach(models, id: \.self) { Text($0).tag($0) }
                }
            }
            TextField("Server", text: $baseURL)
        } footer: {
            Text("With a server on this Mac, your words never leave it.")
                .foregroundStyle(.secondary)
        }
        // Runs again, dropping the old request, whenever the address changes.
        .task(id: baseURL) { await detect() }
    }

    @ViewBuilder private var status: some View {
        switch detection {
        case .looking:
            ProgressView().controlSize(.small)
        case let .found(models) where models.isEmpty:
            Label("Running, but no models. Run: ollama pull llama3.2", systemImage: "exclamationmark.circle")
                .foregroundStyle(.orange)
        case let .found(models):
            Label("Running, \(models.count) model\(models.count == 1 ? "" : "s")", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case let .missing(message):
            Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
        }
    }

    private func detect() async {
        detection = .looking
        do {
            let models = OllamaProcessor.usable(try await catalog.models(for: .ollama, baseURL: baseURL))
            guard !Task.isCancelled else { return }
            if let first = models.first, !models.contains(model) { model = first }
            detection = .found(models)
        } catch {
            guard !Task.isCancelled else { return }
            detection = .missing(OllamaProcessor.notRunning)
        }
    }
}
