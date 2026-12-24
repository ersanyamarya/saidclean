import SwiftUI

struct IslandMetrics: Equatable {
    /// The camera housing to keep clear; zero on a screen without one.
    let notchWidth: CGFloat
    let barHeight: CGFloat

    static let panelSize = CGSize(width: 460, height: 150)
    /// Room on each side of the notch for a label or the level bars.
    private static let wing: CGFloat = 110

    var compactWidth: CGFloat { max(notchWidth + 2 * Self.wing, 320) }
    var expandedWidth: CGFloat { min(compactWidth + 30, Self.panelSize.width) }
}

/// A black shape that grows out of the notch: status beside the camera, words below it.
struct IslandView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: OverlayModel
    let metrics: IslandMetrics
    let dismiss: () -> Void

    private var detail: String? {
        switch model.state {
        case let .listening(transcript, _): transcript.isEmpty ? nil : transcript
        case let .success(message): message == DeliveryResult.pasted.message ? nil : message
        case let .fallback(message), let .notPasted(message), let .error(message): message
        case .processing, .noSpeech, .cancelled: nil
        }
    }

    private var width: CGFloat {
        guard model.isExpanded else { return max(metrics.notchWidth, 120) }
        return detail == nil ? metrics.compactWidth : metrics.expandedWidth
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                leading
                Spacer(minLength: metrics.notchWidth)
                trailing
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: metrics.barHeight)
            if let detail, model.isExpanded {
                body(detail)
            }
        }
        .frame(width: width)
        .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20))
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20))
        // Black in both appearances, so it reads as part of the hardware.
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: width)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: detail == nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func body(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.system(size: 13))
                // The newest words matter, so truncate the start.
                .lineLimit(2)
                .truncationMode(.head)
                .fixedSize(horizontal: false, vertical: true)
            if case .error = model.state {
                Button("Dismiss", action: dismiss).controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 2)
        .padding(.bottom, 12)
    }

    private var leading: some View {
        HStack(spacing: 6) {
            icon
            Text(model.state.title(mode: model.mode)).fontWeight(.semibold)
        }
    }

    @ViewBuilder private var icon: some View {
        switch model.state {
        case .listening: Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(Theme.accent)
        case .processing: ProgressView().controlSize(.mini)
        case .success: Image(systemName: "checkmark").foregroundStyle(.green)
        case .noSpeech: Image(systemName: "mic.slash").foregroundStyle(.secondary)
        case .cancelled: Image(systemName: "xmark").foregroundStyle(.secondary)
        case .fallback: Image(systemName: "arrow.uturn.backward").foregroundStyle(.orange)
        case .notPasted: Image(systemName: "doc.on.clipboard").foregroundStyle(.orange)
        case .error: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.accent)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch model.state {
        case let .listening(_, levels):
            WaveformView(levels: Array(levels.suffix(14)), height: 20)
                .frame(width: 68, alignment: .trailing)
        case .processing:
            Text("esc to cancel").font(.system(size: 11)).foregroundStyle(.secondary)
        case .success where detail == nil:
            Text("Pasted")
        default:
            EmptyView()
        }
    }
}
