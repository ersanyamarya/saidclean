import SwiftUI

struct PromptTab: View {
    @AppStorage(SettingsKeys.promptChoice) private var saved: String?
    @AppStorage(SettingsKeys.cleanupPrompt) private var custom = CleanupPrompt.default

    private var choice: Binding<PromptChoice> {
        Binding { .resolve(saved: saved, custom: custom) } set: { saved = $0.rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Prompt", selection: choice) {
                ForEach(PromptChoice.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(explanation)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if choice.wrappedValue == .custom {
                TextEditor(text: $custom)
                    .font(.body)
                    .accessibilityLabel("Cleanup prompt")
                Button("Reset Text") { UserDefaults.standard.removeObject(forKey: SettingsKeys.cleanupPrompt) }
                    .disabled(custom == CleanupPrompt.default)
            } else {
                ScrollView {
                    Text(CleanupPrompt.system(choice: choice.wrappedValue, custom: nil))
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(20)
    }

    private var explanation: String {
        switch choice.wrappedValue {
        case .listsAndQuotes: "Numbers the lists you speak and adds quotes around what you quote."
        case .standard: "Removes fillers and fixes corrections and punctuation. A little faster."
        case .custom: "Your own instructions. A blank prompt uses Lists and quotes."
        }
    }
}
