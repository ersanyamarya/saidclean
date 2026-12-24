import SwiftUI

struct PromptTab: View {
    @AppStorage(SettingsKeys.cleanupPrompt) private var prompt = CleanupPrompt.default

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Instructions for cleaning up your dictation. A blank prompt uses the default.")
                .foregroundStyle(.secondary)
            TextEditor(text: $prompt)
                .font(.body)
                .accessibilityLabel("Cleanup prompt")
            Button("Reset to Default") { UserDefaults.standard.removeObject(forKey: SettingsKeys.cleanupPrompt) }
                .disabled(prompt == CleanupPrompt.default)
        }
        .padding(20)
    }
}

struct ProviderTab: View {
    @AppStorage(SettingsKeys.cleanupTimeout) private var timeout = CleanupRunner.defaultTimeout
    @State private var status = OnDeviceProcessor.status

    var body: some View {
        Form {
            Section("On-device (Apple Intelligence)") {
                Label(status.explanation,
                      systemImage: status == .available ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(status == .available ? .green : .orange)
            }
            Section {
                LabeledContent("Timeout: \(Int(timeout)) s") {
                    Slider(value: $timeout, in: CleanupRunner.timeoutRange, step: 1)
                        .accessibilityLabel("Cleanup timeout in seconds")
                }
            } footer: {
                Text("If cleanup takes longer, your words are pasted as spoken.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = OnDeviceProcessor.status
        }
    }
}
