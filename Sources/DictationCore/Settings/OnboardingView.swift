import SwiftUI

struct OnboardingView: View {
    let permissions: PermissionsService
    let speechAssets: SpeechAssetService
    let hotkeys: HotkeyService
    let finish: () -> Void
    @State private var sample = ""

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach(PermissionKind.allCases, id: \.self) { PermissionRow(service: permissions, kind: $0) }
                } header: {
                    Text("1. Allow Saidclean to hear and paste")
                }
                SpeechFilesSection(header: "2. Speech files", speechAssets: speechAssets)
                Section {
                    HotkeyRecorder(hotkeys: hotkeys)
                    if let error = hotkeys.errorMessage {
                        Text(error).foregroundStyle(.orange)
                    }
                } header: {
                    Text("3. Choose your shortcut")
                } footer: {
                    Text("Launchers and AI apps often use ⌥Space. If nothing happens when you press it, record another.")
                        .foregroundStyle(.secondary)
                }
                OnDeviceSection(header: "4. Cleanup")
            }
            .formStyle(.grouped)
            // Outside the scrolling form, so the last step is always in sight.
            VStack(alignment: .leading, spacing: 6) {
                Text("5. Try it").font(.headline)
                Text("Click in the box, press \(hotkeys.hotkey.label), speak, and press it again.")
                    .foregroundStyle(.secondary)
                TextEditor(text: $sample)
                    .font(.body)
                    .frame(height: 64)
                    .border(.separator)
                    .accessibilityLabel("Test dictation")
            }
            .padding(.horizontal, 20)
            HStack {
                Button("Skip", action: finish)
                Spacer()
                Button("Done", action: finish).buttonStyle(.borderedProminent).disabled(sample.isEmpty)
            }
            .padding(12)
        }
        .frame(width: 540, height: 720)
        .modifier(PermissionPolling(service: permissions))
    }
}
