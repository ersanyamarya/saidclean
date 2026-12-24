import ServiceManagement
import SwiftUI

struct LaunchAtLoginSection: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    private var isOn: Binding<Bool> {
        Binding {
            status == .enabled || status == .requiresApproval
        } set: { wanted in
            do {
                if wanted {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                errorMessage = nil
            } catch {
                errorMessage = "macOS would not change this: \(error.localizedDescription)"
            }
            status = SMAppService.mainApp.status
        }
    }

    var body: some View {
        Section {
            Toggle("Launch at login", isOn: isOn)
            if status == .requiresApproval {
                HStack {
                    Text("Needs your approval in Login Items.").foregroundStyle(.orange)
                    Spacer()
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.orange)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }
}
