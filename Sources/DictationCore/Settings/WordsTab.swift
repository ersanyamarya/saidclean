import SwiftUI

struct WordsTab: View {
    let speechAssets: SpeechAssetService
    @State private var words = CustomWords.load()
    @State private var newWord = ""

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Add words", text: $newWord, prompt: Text("Names or terms, separated by commas"))
                        .onSubmit(add)
                    Button("Add", action: add).disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ForEach(words, id: \.self) { word in
                    HStack {
                        Text(word)
                        Spacer()
                        Button {
                            save(words.filter { $0 != word })
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(word)")
                    }
                }
            } header: {
                Text("Custom words")
            } footer: {
                Text("Help supported models recognize names and specialized terms. Fuzzy correction is currently limited to words using A-Z and numbers.")
                    .foregroundStyle(.secondary)
            }
            if !words.isEmpty, speechAssets.state != .ready {
                SpeechFilesSection(header: "Speech files for custom words", speechAssets: speechAssets)
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        save(CustomWords.adding(newWord, to: words))
        newWord = ""
    }

    private func save(_ updated: [String]) {
        words = updated
        UserDefaults.standard.set(updated, forKey: SettingsKeys.customWords)
        // The first word needs a second set of Apple's speech files.
        Task { await speechAssets.prepare() }
    }
}
