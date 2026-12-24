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
