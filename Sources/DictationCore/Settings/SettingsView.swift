import AppKit
import SwiftUI

struct SettingsView: View {
    let permissions: PermissionsService
    let previewOverlay: () -> Void

    var body: some View {
        TabView {
            GeneralTab(previewOverlay: previewOverlay)
                .tabItem { Label("General", systemImage: "gearshape") }
            PermissionsTab(service: permissions)
                .tabItem { Label("Permissions", systemImage: "lock.shield") }
        }
        .frame(width: 520, height: 320)
    }
}

private struct GeneralTab: View {
    @AppStorage(SettingsKeys.hideMenuBarIcon) private var hideMenuBarIcon = false
    let previewOverlay: () -> Void

    var body: some View {
        Form {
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

    var body: some View {
        Form {
            ForEach(PermissionKind.allCases, id: \.self) { kind in
                row(kind)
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
