import AppKit
import SwiftUI

@MainActor
final class OverlayController {
    private let model = OverlayModel()
    private var panel: OverlayPanel?
    private var dismissal: Task<Void, Never>?
    private var previewing: Task<Void, Never>?
    /// Set while the island shrinks back into the notch.
    private var closing: Task<Void, Never>?

    /// Builds the panel early, so the first dictation does not wait for it.
    func prepare() {
        panel = panel ?? makePanel()
    }

    func setMode(_ name: String?) {
        model.mode = name
    }

    /// Real content always wins over a running preview.
    func show(_ state: OverlayState) {
        previewing?.cancel()
        present(state)
    }

    private func present(_ state: OverlayState) {
        dismissal?.cancel()
        if state.title != model.state.title { announce(state) }
        model.state = state
        let panel = panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible || closing != nil {
            closing?.cancel()
            closing = nil
            position(panel)
            panel.orderFrontRegardless()
            // On the next pass, so the island has a small size to grow from.
            Task { self.model.isExpanded = true }
        }
        if let delay = state.autoDismissAfter {
            dismissal = Task { [weak self] in
                try? await Task.sleep(for: delay)
                if !Task.isCancelled { self?.dismiss() }
            }
        }
    }

    /// The panel never has focus, so VoiceOver would not find its changes. Listening is not announced:
    /// the microphone would pick the voice up.
    private func announce(_ state: OverlayState) {
        guard let announcement = state.announcement else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: announcement,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    func dismiss() {
        dismissal?.cancel()
        model.isExpanded = false
        guard model.island != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel?.orderOut(nil)
            return
        }
        closing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
            self?.closing = nil
        }
    }

    /// Draws now instead of on the next run loop pass, so timing covers what the user sees.
    func flush() {
        panel?.displayIfNeeded()
    }

    /// Walks through every state with sample content.
    func preview() {
        previewing?.cancel()
        dismiss()
        model.mode = nil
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

    private func position(_ panel: NSPanel) {
        let choice = OverlayPosition.current
        let screens = NSScreen.screens.map(OverlayPlacement.Screen.init)
        let pointer = NSEvent.mouseLocation
        if choice == .notch, let screen = OverlayPlacement.screen(for: pointer, in: screens) {
            model.island = IslandMetrics(notchWidth: screen.notchWidth, barHeight: screen.barHeight)
        } else {
            model.island = nil
        }
        panel.hasShadow = model.island == nil
        let size = model.island == nil ? CGSize(width: 420, height: 180) : IslandMetrics.panelSize
        panel.setContentSize(size)
        if let origin = OverlayPlacement.origin(size: size, pointer: pointer, screens: screens, position: choice) {
            panel.setFrameOrigin(origin)
        }
    }
}

extension OverlayPlacement.Screen {
    @MainActor
    init(_ screen: NSScreen) {
        let notched = screen.safeAreaInsets.top > 0
        let sides = (screen.auxiliaryTopLeftArea?.width ?? 0) + (screen.auxiliaryTopRightArea?.width ?? 0)
        self.init(
            frame: screen.frame,
            visible: screen.visibleFrame,
            notchWidth: notched ? screen.frame.width - sides : 0,
            barHeight: notched ? screen.safeAreaInsets.top : 32
        )
    }
}
