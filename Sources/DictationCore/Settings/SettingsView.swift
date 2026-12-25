import AppKit
import SwiftUI

struct SettingsView: View {
    let permissions: PermissionsService
    let speechAssets: SpeechAssetService
    let hotkeys: HotkeyService
    let providers: ProviderSettings
    let history: HistoryModel
    let showOnboarding: () -> Void
    let previewOverlay: () -> Void

    var body: some View {
        TabView {
            GeneralTab(hotkeys: hotkeys, showOnboarding: showOnboarding, previewOverlay: previewOverlay)
                .tabItem { Label("General", systemImage: "gearshape") }
            ProviderTab(settings: providers)
                .tabItem { Label("Provider", systemImage: "wand.and.stars") }
            WordsTab(speechAssets: speechAssets)
                .tabItem { Label("Words", systemImage: "character.book.closed") }
            PromptTab()
                .tabItem { Label("Prompt", systemImage: "text.quote") }
            WorkflowsTab(providers: providers)
                .tabItem { Label("Workflows", systemImage: "arrow.triangle.branch") }
            HistoryTab(history: history)
                .tabItem { Label("History", systemImage: "clock") }
            PermissionsTab(service: permissions, speechAssets: speechAssets)
                .tabItem { Label("Permissions", systemImage: "lock.shield") }
        }
        // Keeps the tabs clear of the title bar.
        .padding(.top, 12)
        .frame(width: 640, height: 560)
    }
}

private struct GeneralTab: View {
    @AppStorage(SettingsKeys.hideMenuBarIcon) private var hideMenuBarIcon = false
    @AppStorage(SettingsKeys.leaveCopyOnClipboard) private var leaveCopy = true
    @AppStorage(SettingsKeys.holdToTalk) private var holdToTalk = false
    let hotkeys: HotkeyService
    let showOnboarding: () -> Void
    @AppStorage(SettingsKeys.overlayPosition) private var position = OverlayPosition.notch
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
            ShortcutsSection(hotkeys: hotkeys)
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
            LaunchAtLoginSection()
            Section {
                Picker("Overlay position", selection: $position) {
                    ForEach(OverlayPosition.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Button("Show Setup Guide", action: showOnboarding)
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
            ForEach(PermissionKind.allCases, id: \.self) { PermissionRow(service: service, kind: $0) }
            SpeechFilesSection(header: "Speech files", speechAssets: speechAssets)
        }
        .formStyle(.grouped)
        .modifier(PermissionPolling(service: service))
    }
}

/// No notification exists for permission changes, so poll while the view is shown.
struct PermissionPolling: ViewModifier {
    let service: PermissionsService

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                service.refresh()
            }
            .task {
                while !Task.isCancelled {
                    service.refresh()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}

struct SpeechFilesSection: View {
    let header: String
    let speechAssets: SpeechAssetService

    var body: some View {
        Section(header) {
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
}

struct PermissionRow: View {
    let service: PermissionsService
    let kind: PermissionKind

    var body: some View {
        let status = service.status(of: kind)
        HStack(alignment: .firstTextBaseline) {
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
