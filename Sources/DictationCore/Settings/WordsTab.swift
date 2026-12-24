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
                if !words.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(words, id: \.self) { word in
                            WordPill(word: word) { save(words.filter { $0 != word }) }
                        }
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

private struct WordPill: View {
    let word: String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Text(word).lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(word)")
            .help("Remove \(word)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 3)
        .padding(.vertical, 2)
        .background(.quaternary, in: .capsule)
    }
}

/// Places views left to right and starts a new row when the next one does not fit.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(width: width, subviews: subviews)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var origin = CGPoint.zero
        var rowHeight: CGFloat = 0
        return subviews.map { subview in
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if origin.x > 0, origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + rowHeight + spacing)
                rowHeight = 0
            }
            defer { origin.x += size.width + spacing }
            rowHeight = max(rowHeight, size.height)
            return CGRect(origin: origin, size: size)
        }
    }
}
