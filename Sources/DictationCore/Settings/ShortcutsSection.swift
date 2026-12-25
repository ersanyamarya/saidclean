import SwiftUI

/// The shortcuts besides the main one, each with its own workflow and selection setting.
struct ShortcutsSection: View {
    let hotkeys: HotkeyService
    @AppStorage(SettingsKeys.workflows) private var saved = Data()

    var body: some View {
        Section {
            ForEach(hotkeys.extras) { shortcut in
                HStack {
                    RecorderButton(hotkeys: hotkeys, title: shortcut.hotkey?.label ?? "Record shortcut") { keys in
                        var new = shortcut
                        new.hotkey = keys
                        hotkeys.update(new)
                    }
                    Picker("Workflow", selection: binding(shortcut, \.workflow)) {
                        Text("Menu Mode").tag(WorkflowChoice.followMode)
                        Text("No workflow").tag(WorkflowChoice.off)
                        ForEach(Workflow.decode(saved)) { Text($0.name).tag(WorkflowChoice.workflow($0.id)) }
                    }
                    .labelsHidden()
                    Toggle("Add selection", isOn: binding(shortcut, \.addsSelection))
                        .toggleStyle(.checkbox)
                    Button("Remove", systemImage: "minus.circle") { hotkeys.remove(shortcut.id) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
            Button("Add Shortcut", action: hotkeys.add)
        } header: {
            Text("More shortcuts")
        } footer: {
            Text("Add selection pastes the selected text, unchanged, under what you said. No AI model reads it.")
                .foregroundStyle(.secondary)
        }
    }

    private func binding<Value>(_ shortcut: Shortcut, _ key: WritableKeyPath<Shortcut, Value>) -> Binding<Value> {
        Binding(get: { shortcut[keyPath: key] }) { value in
            var new = shortcut
            new[keyPath: key] = value
            hotkeys.update(new)
        }
    }
}
