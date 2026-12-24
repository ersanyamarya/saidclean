import AppKit
import SwiftUI

@MainActor
final class OverlayController {
    private let model = OverlayModel()
    private var panel: OverlayPanel?
    private var dismissal: Task<Void, Never>?
    private var previewing: Task<Void, Never>?

    /// Builds the panel early, so the first dictation does not wait for it.
    func prepare() {
        panel = panel ?? makePanel()
    }

    /// Real content always wins over a running preview.
    func show(_ state: OverlayState) {
        previewing?.cancel()
        present(state)
    }

    private func present(_ state: OverlayState) {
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

    /// Draws now instead of on the next run loop pass, so timing covers what the user sees.
    func flush() {
        panel?.displayIfNeeded()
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
                    self?.present(.listening(transcript: "This is a preview. Keep typing in your app.", levels: levels))
                    try await Task.sleep(for: .milliseconds(100))
                }
                for state: OverlayState in [
                    .processing,
                    .noSpeech,
                    .success("Pasted."),
                    .fallback("Used raw transcript."),
                    .error("This is what an error looks like."),
                ] {
                    self?.present(state)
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
