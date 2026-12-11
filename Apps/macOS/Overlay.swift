import AppKit
import SwiftUI

/// The pill at the bottom of the screen. A non-activating panel that ignores the mouse, so the app being typed into
/// keeps focus throughout.
@MainActor
final class Overlay {
    private let panel: NSPanel
    private let dictation: Dictation
    private static let size = NSSize(width: 260, height: 56)

    init(dictation: Dictation) {
        self.dictation = dictation
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: OverlayView(dictation: dictation))
        follow()
    }

    /// Shows the panel whenever there is something to show, on the screen the pointer is on.
    private func follow() {
        withObservationTracking {
            _ = dictation.status
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.follow()
            }
        }
    }

    private func update() {
        guard dictation.status != .idle else { return panel.orderOut(nil) }
        if !panel.isVisible {
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
            if let frame = screen?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x: frame.midX - Self.size.width / 2, y: frame.minY + 40))
            }
        }
        panel.orderFrontRegardless()
    }
}

private struct OverlayView: View {
    let dictation: Dictation

    var body: some View {
        HStack(spacing: 10) {
            switch dictation.status {
            case .idle, .recording:
                Image(systemName: "mic.fill").foregroundStyle(.red)
                LevelBars(level: dictation.level)
                Text("กำลังฟัง").foregroundStyle(.secondary)
            case .transcribing:
                ProgressView().controlSize(.small)
                Text("กำลังถอดเสียง")
            case .notice(let notice):
                Image(systemName: notice.symbol)
                Text(notice.text).lineLimit(2)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.snappy(duration: 0.2), value: dictation.status)
    }
}

/// Five bars that follow the loudness, the middle ones the most.
private struct LevelBars: View {
    let level: Float
    private let weights: [Float] = [0.45, 0.75, 1, 0.75, 0.45]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(weights.indices, id: \.self) { i in
                Capsule()
                    .frame(width: 3, height: CGFloat(4 + 18 * level * weights[i]))
            }
        }
        .frame(height: 22)
        .animation(.linear(duration: 0.1), value: level)
    }
}
