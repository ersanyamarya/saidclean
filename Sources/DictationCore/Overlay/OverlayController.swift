import AppKit
import SwiftUI

@MainActor
final class OverlayController {
    private let model = OverlayModel()
    private var panel: OverlayPanel?
    private var dismissal: Task<Void, Never>?
    private var previewing: Task<Void, Never>?

    func show(_ state: OverlayState) {
        dismissal?.cancel()
        model.state = state
        let panel = panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible {
            position(panel)
            panel.orderFrontRegardless()
        }
        if let delay = state.autoDismissAfter {
            dismissal = Task { [weak self] in
                try? await Task.sleep(for: delay)
                if !Task.isCancelled { self?.dismiss() }
            }
        }
    }

    func dismiss() {
        dismissal?.cancel()
        panel?.orderOut(nil)
    }

    /// Walks through every state with sample content.
    func preview() {
        previewing?.cancel()
        dismiss()
        previewing = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(3))
                for step in 0..<40 {
                    let levels = (0..<40).map { Float(abs(sin(Double($0 + step) * 0.45))) }
                    self?.show(.listening(transcript: "This is a preview. Keep typing in your app.", levels: levels))
                    try await Task.sleep(for: .milliseconds(100))
                }
                for state: OverlayState in [
                    .processing,
                    .success("Pasted."),
                    .fallback("Used raw transcript."),
                    .error("This is what an error looks like."),
                ] {
                    self?.show(state)
                    try await Task.sleep(for: .seconds(1.5))
                }
                self?.dismiss()
            } catch {}
        }
    }

    private func makePanel() -> OverlayPanel {
        let panel = OverlayPanel()
        let view = OverlayView(model: model) { [weak self] in
            self?.previewing?.cancel()
            self?.dismiss()
        }
        panel.contentView = NSHostingView(rootView: view)
        return panel
    }

    /// Bottom center of the screen the pointer is on.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 40))
    }
}
