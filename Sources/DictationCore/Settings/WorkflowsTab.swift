import SwiftUI

struct WorkflowsTab: View {
    let providers: ProviderSettings
    @AppStorage(SettingsKeys.workflows) private var data = Data()
    @AppStorage(SettingsKeys.workflowMode) private var mode = ""
    @State private var selected: UUID?

    private var workflows: [Workflow] { Workflow.decode(data) }

    var body: some View {
        Form {
            Section {
                if !workflows.isEmpty {
                    Picker("Workflow", selection: Binding { current?.id } set: { selected = $0 }) {
                        ForEach(workflows) { Text($0.name.isEmpty ? "Untitled" : $0.name).tag(Optional($0.id)) }
                    }
                }
                HStack {
                    Button("New Workflow", action: add)
                    Spacer()
                    if current != nil { Button("Delete", role: .destructive, action: delete) }
                }
            } footer: {
                Text("A workflow rewrites your cleaned text before it is pasted. Pick one as the mode in the menu bar.")
                    .foregroundStyle(.secondary)
            }
            if let current {
                // A new identity per workflow, so the list of models never carries over.
                WorkflowEditor(workflow: binding(current), catalog: providers.catalog).id(current.id)
            }
        }
        .formStyle(.grouped)
    }

    private var current: Workflow? {
        workflows.first { $0.id == selected } ?? workflows.first
    }

    private func binding(_ workflow: Workflow) -> Binding<Workflow> {
        Binding {
            workflows.first { $0.id == workflow.id } ?? workflow
        } set: { changed in
            data = Workflow.encode(workflows.map { $0.id == changed.id ? changed : $0 })
        }
    }

    private func add() {
        let new = Workflow(name: "New workflow", prompt: "")
        data = Workflow.encode(workflows + [new])
        selected = new.id
    }

    private func delete() {
        guard let id = current?.id else { return }
        if mode == id.uuidString { mode = "" }
        data = Workflow.encode(workflows.filter { $0.id != id })
        selected = nil
    }
}

private struct WorkflowEditor: View {
    @Binding var workflow: Workflow
    let catalog: ModelCatalog
    @State private var models: [String] = []
    @State private var note: String?

    var body: some View {
        Section {
            TextField("Name", text: $workflow.name)
            Picker("Provider", selection: $workflow.provider) {
                ForEach(ProviderKind.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            .onChange(of: workflow.provider) {
                workflow.model = workflow.kind.defaultModel
                models = []
                note = nil
            }
            if workflow.kind != .onDevice {
                HStack {
                    TextField("Model", text: $workflow.model, prompt: Text("Same as in Settings → Provider"))
                    if models.isEmpty {
                        Button("Find Models", action: findModels)
                    } else {
                        Menu("Choose (\(models.count))") {
                            ForEach(models, id: \.self) { name in Button(name) { workflow.model = name } }
                        }
                        .fixedSize()
                    }
                }
                if let note { Text(note).foregroundStyle(.orange) }
            }
        } footer: {
            if workflow.kind != .onDevice {
                Text("Your text and this prompt are sent to the server set up in Settings → Provider, with its API key.")
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            TextEditor(text: $workflow.prompt)
                .font(.body)
                .frame(height: 140)
                .accessibilityLabel("Workflow prompt")
        } header: {
            Text("Prompt")
        } footer: {
            Text("Put \(Workflow.placeholder) where your words go, or leave it out to send them after the prompt.")
                .foregroundStyle(.secondary)
        }
    }

    private func findModels() {
        note = nil
        let kind = workflow.kind
        let baseURL = UserDefaults.standard.string(forKey: kind.baseURLKey) ?? kind.defaultBaseURL
        Task {
            do {
                let found = try await catalog.models(for: kind, baseURL: baseURL)
                guard kind == workflow.kind else { return }
                models = kind == .ollama ? OllamaProcessor.usable(found) : found
                if models.isEmpty { note = "The server has no models." }
            } catch {
                note = error.localizedDescription
            }
        }
    }
}
