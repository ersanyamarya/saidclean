import Observation
import SwiftUI

@MainActor
@Observable
final class OverlayModel {
    var state: OverlayState = .processing
}

struct OverlayView: View {
    let model: OverlayModel
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            content
        }
        .padding(16)
        .frame(width: 420, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private var header: some View {
        HStack(spacing: 6) {
            icon
            Text(model.state.title).font(.headline)
        }
    }

    @ViewBuilder private var icon: some View {
        switch model.state {
        case .listening: Image(systemName: "circle.fill").font(.caption2).foregroundStyle(Theme.accent)
        case .processing: ProgressView().controlSize(.small)
        case .noSpeech: Image(systemName: "mic.slash.fill").foregroundStyle(.secondary)
        case .success: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .notPasted: Image(systemName: "doc.on.clipboard").foregroundStyle(.orange)
        case .fallback: Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(.orange)
        case .error: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.accent)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case let .listening(transcript, levels):
            WaveformView(levels: levels)
            if !transcript.isEmpty {
                // The newest words matter, so truncate the start.
                Text(transcript).lineLimit(3).truncationMode(.head)
            }
        case .processing, .noSpeech:
            EmptyView()
        case let .success(message), let .fallback(message), let .notPasted(message):
            Text(message)
        case let .error(message):
            Text(message).fixedSize(horizontal: false, vertical: true)
            Button("Dismiss", action: dismiss)
        }
    }
}

private struct WaveformView: View {
    let levels: [Float]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 3, height: 4 + 28 * CGFloat(min(max(level, 0), 1)))
            }
        }
        .frame(height: 32)
        .accessibilityHidden(true)
    }
}
