import AppKit
import SwiftUI
import WaoCore

/// The pill at the bottom of the screen. A non-activating panel that ignores the mouse, so the app being typed into
/// keeps focus throughout.
@MainActor
final class Overlay {
    /// Made anew each time the pill appears. A panel kept for the app's life can end up on one Space only, despite
    /// `.canJoinAllSpaces` (seen after the displays slept and woke), and then never shows on any other.
    private var panel: NSPanel?
    private let dictation: Dictation
    private static let size = NSSize(width: 440, height: 160)

    init(dictation: Dictation) {
        self.dictation = dictation
        follow()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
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
        return panel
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
        guard dictation.status != .idle else {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        if let panel { return panel.orderFrontRegardless() }
        let panel = makePanel()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - Self.size.width / 2, y: frame.minY + 40))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

private struct OverlayView: View {
    let dictation: Dictation
    @State private var levels = Array(repeating: Float(0), count: MaiEkWave.perSide + 1)

    var body: some View {
        VStack(spacing: 10) {
            if dictation.status == .recording, let heard = dictation.heard {
                HeardCard(heard: heard).transition(.opacity)
            } else if case .polishing(let raw, _) = dictation.status {
                HeardCard(heard: Heard(text: raw, clipped: false)).transition(.opacity)
            }
            pill
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.snappy(duration: 0.2), value: dictation.status)
        .animation(.snappy(duration: 0.2), value: dictation.heard)
        .task(id: look) {
            guard let look else { return }
            while !Task.isCancelled {
                levels = Array(levels.dropFirst()) + [nextLevel(look, at: Date())]
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private var pill: some View {
        HStack(spacing: 14) {
            switch dictation.status {
            case .idle, .recording, .transcribing, .pasted:
                if let icon = dictation.frontApp?.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 26, height: 26)
                }
                mark.frame(width: 72, height: 26)
                if dictation.willPolish, dictation.status != .pasted {
                    Text("✦").font(.ink(13)).foregroundStyle(Palette.secondary).accessibilityLabel("เรียบเรียง")
                }
            case .polishing(_, let since):
                if let icon = dictation.frontApp?.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 26, height: 26)
                }
                Polishing(since: since)
            case .notice(let notice):
                Image(systemName: notice.symbol)
                Text(notice.text).lineLimit(2)
            }
        }
        .font(.ink(14, .medium))
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Palette.canvas, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
    }

    private var look: MaiEkWave.Look? {
        switch dictation.status {
        case .recording: .live
        case .transcribing: .shimmer
        case .idle, .polishing, .pasted, .notice: nil
        }
    }

    @ViewBuilder private var mark: some View {
        switch look {
        case .live:
            MaiEkWave(levels: levels, look: .live, size: 24).foregroundStyle(Palette.live)
        case .shimmer, .breathing:
            MaiEkWave(levels: levels, look: .shimmer, size: 24)
        case nil:
            Image("InkTick", label: Text("วางแล้ว"))
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
        }
    }

    /// The microphone while recording; a low sine while transcribing, as on the iPhone.
    private func nextLevel(_ look: MaiEkWave.Look, at now: Date) -> Float {
        switch look {
        case .live: dictation.level
        case .shimmer: Float(0.16 + 0.1 * sin(now.timeIntervalSinceReferenceDate * 2 * .pi / 0.9))
        case .breathing: 0
        }
    }
}

/// A breathing ไม้เอก while the polisher works; after a moment, how to stop waiting.
private struct Polishing: View {
    let since: Date
    @State private var showsEscape = false

    var body: some View {
        HStack(spacing: 10) {
            MaiEkWave(levels: Array(repeating: 0, count: MaiEkWave.perSide + 1), look: .breathing, size: 24)
                .phaseAnimator([1, 0.35]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.9) }
                .frame(height: 26)
            Text("กำลังเรียบเรียง…")
            if showsEscape {
                Text("esc วางเลย").foregroundStyle(Palette.tertiary).transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.2), value: showsEscape)
        .task(id: since) {
            showsEscape = false
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { showsEscape = true }
        }
    }
}

/// The words heard so far, above the pill: two lines at most, the start cut off so the newest words stay in view.
/// Each new word rises into place and fades in, one after another.
private struct HeardCard: View {
    private static let width: CGFloat = 380
    private static let font = NSFont(name: InkFont.medium, size: 16) ?? .systemFont(ofSize: 16, weight: .medium)
    private static let oneLine = height("ก")
    private static let twoLines = height("ก\nก")

    let heard: Heard
    @State private var words: [RisingWord] = []
    @State private var settled = true

    var body: some View {
        let shown = Self.tail(of: words, clipped: heard.clipped)
        let plain = shown.cut + shown.words.map(\.text).joined()
        text(shown)
            .font(.ink(16, .medium))
            .foregroundStyle(Palette.ink)
            .lineLimit(2)
            .truncationMode(.head)
            // A line or less hugs its words; more wraps at the full width.
            .frame(width: Self.height(plain) > Self.oneLine + 0.5 ? Self.width : nil, alignment: .leading)
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Palette.canvas, in: InkShape.card)
            .overlay(InkShape.card.strokeBorder(Palette.ink, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
            .onChange(of: heard.text, initial: true) { _, text in
                words = RisingWord.update(words, to: text, at: Date())
            }
            .task(id: words.last?.born) {
                guard let last = words.last?.born else { return }
                settled = false
                try? await Task.sleep(for: .seconds(max(0, last.timeIntervalSinceNow) + RisingWord.duration))
                if !Task.isCancelled { settled = true }
            }
    }

    @ViewBuilder private func text(_ shown: (cut: String, words: ArraySlice<RisingWord>)) -> some View {
        if #available(macOS 15, *) {
            let text = shown.words.reduce(Text(shown.cut)) { $0 + Text($1.text).customAttribute(Born(date: $1.born)) }
            TimelineView(.animation(paused: settled)) { context in
                text.textRenderer(RisingWords(now: settled ? .distantFuture : context.date))
            }
        } else {
            Text(shown.cut + shown.words.map(\.text).joined())
        }
    }

    /// The most words from the end that fit in two lines, behind "…" when the start is cut. Truncating the head
    /// of a two-line `Text` would put the "…" in the second line, mid-sentence.
    static func tail(of words: [RisingWord], clipped: Bool) -> (cut: String, words: ArraySlice<RisingWord>) {
        let joined = { (from: Int) in words[from...].map(\.text).joined() }
        if !clipped, fits(joined(0)) { return ("", words[...]) }
        var low = 0, high = max(words.count - 1, 0)
        while low < high {
            let mid = (low + high) / 2
            if fits("…" + joined(mid)) { high = mid } else { low = mid + 1 }
        }
        return ("…", words[low...])
    }

    private static func fits(_ text: String) -> Bool {
        height(text) <= twoLines + 0.5
    }

    private static func height(_ text: String) -> CGFloat {
        (text as NSString).boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude),
                                        options: .usesLineFragmentOrigin, attributes: [.font: font]).height
    }
}
