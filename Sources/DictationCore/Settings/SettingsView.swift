import AppKit
import SwiftUI

struct SettingsView: View {
    let permissions: PermissionsService
    let speechAssets: SpeechAssetService
    let hotkeys: HotkeyService
    let providers: ProviderSettings
    let history: HistoryModel
    let previewOverlay: () -> Void

    var body: some View {
        TabView {
            GeneralTab(hotkeys: hotkeys, previewOverlay: previewOverlay)
                .tabItem { Label("General", systemImage: "gearshape") }
            ProviderTab(settings: providers)
                .tabItem { Label("Provider", systemImage: "wand.and.stars") }
            PromptTab()
                .tabItem { Label("Prompt", systemImage: "text.quote") }
            HistoryTab(history: history)
                .tabItem { Label("History", systemImage: "clock") }
            PermissionsTab(service: permissions, speechAssets: speechAssets)
                .tabItem { Label("Permissions", systemImage: "lock.shield") }
        }
        .frame(width: 640, height: 560)
    }
}

private struct GeneralTab: View {
    @AppStorage(SettingsKeys.hideMenuBarIcon) private var hideMenuBarIcon = false
    @AppStorage(SettingsKeys.leaveCopyOnClipboard) private var leaveCopy = true
    @AppStorage(SettingsKeys.holdToTalk) private var holdToTalk = false
    let hotkeys: HotkeyService
    let previewOverlay: () -> Void

    var body: some View {
        Form {
            Section {
                HotkeyRecorder(hotkeys: hotkeys)
                Picker("Shortcut behaviour", selection: $holdToTalk) {
                    Text("Press to start, press to stop").tag(false)
                    Text("Hold to talk").tag(true)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let error = hotkeys.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    Text("Launchers and AI apps often use ⌥Space, and macOS may not report the conflict.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("Leave copy on clipboard", isOn: $leaveCopy)
            } footer: {
                Text("When off, what you had copied before comes back after pasting.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Hide Menu Bar Icon", isOn: $hideMenuBarIcon)
            } footer: {
                Text("While hidden, open Saidclean again from Spotlight or Applications to get back here.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Preview overlay", action: previewOverlay)
            } footer: {
                Text("Starts in 3 seconds, so you can click into another app and keep typing.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct PermissionsTab: View {
    let service: PermissionsService
    let speechAssets: SpeechAssetService

    var body: some View {
        Form {
            ForEach(PermissionKind.allCases, id: \.self) { kind in
                row(kind)
            }
            Section("Speech files") {
                HStack {
                    Text(speechAssets.state.label)
                    Spacer()
                    if case let .downloading(fraction) = speechAssets.state {
                        ProgressView(value: fraction).frame(width: 140)
                    }
                    if case .failed = speechAssets.state {
                        Button("Retry") { Task { await speechAssets.prepare() } }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            service.refresh()
        }
        .task {
            // No notification exists for permission changes, so poll while the tab is shown.
            while !Task.isCancelled {
                service.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func row(_ kind: PermissionKind) -> some View {
        let status = service.status(of: kind)
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                Text(kind.reason).font(.caption).foregroundStyle(.secondary)
                Label(status.label, systemImage: status == .granted ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(status == .granted ? .green : .orange)
            }
            Spacer()
            if status == .notDetermined {
                Button("Request") { Task { await service.request(kind) } }
                    .accessibilityLabel("Request \(kind.title)")
            }
            Button("Open Settings") { service.openSettings(for: kind) }
                .accessibilityLabel("Open \(kind.title) in System Settings")
        }
    }
}
