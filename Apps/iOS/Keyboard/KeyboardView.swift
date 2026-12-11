import SwiftUI
import WaoTyping

struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    let globe: () -> UIView?

    var body: some View {
        ZStack {
            switch model.mode {
            case .typing:
                TypingView(model: model, globe: globe)
            case .emoji:
                EmojiPanel(model: model)
            case .emojiSearch(let query):
                EmojiSearchView(model: model, query: query, globe: globe)
            case .dictation(let dictation):
                DictationView(model: model, dictation: dictation)
            }
        }
        .overlay(alignment: .top) {
            if let notice = model.notice {
                // Floats over the top of the keyboard: its height is fixed, so a notice in the stack pushed keys out.
                Text(notice)
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(Color(.systemYellow).opacity(0.9), in: RoundedRectangle(cornerRadius: 8))
                    .padding(4)
                    .onTapGesture { model.notice = nil }
            }
        }
    }
}

/// ✕ / ไม้เอก wave / ✓ over what has been heard so far, in the style of the reference screenshot.
private struct DictationView: View {
    @ObservedObject var model: KeyboardModel
    let dictation: KeyboardMode.Dictation

    /// The words sit on top where the eye rests; the controls sit at the bottom, within reach of the thumb.
    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let heard = dictation.heard, !heard.text.isEmpty {
                    HeardText(heard: heard, settled: false)
                } else {
                    HStack(spacing: 8) {
                        if !isListening { ProgressView() }
                        Text(caption)
                            .font(.custom(InkFont.medium, fixedSize: 17))
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: HeardText.lineHeight * 3)
            .padding(.horizontal, 20)
            .padding(.top, 16)
            Spacer(minLength: 8)
            HStack {
                Button(action: model.cancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 56, height: 56)
                        .foregroundStyle(Color(.label))
                        .background(Color(.systemGray4), in: Circle())
                }
                .accessibilityLabel("Cancel")
                Spacer()
                LiveWave(levels: model.levels, look: isListening ? .live : .breathing)
                    .frame(height: 56)
                Spacer()
                Button(action: model.confirm) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .bold))
                        .frame(width: 56, height: 56)
                        .foregroundStyle(Color(.systemBackground))
                        .background(Color(.label), in: Circle())
                }
                .disabled(!isListening)
                .opacity(isListening ? 1 : 0.4)
                .accessibilityLabel("Done")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private var isListening: Bool { dictation.phase == .listening }

    private var caption: String {
        switch dictation.phase {
        case .queued, .starting: "กำลังเริ่ม..."
        case .listening: "กำลังฟัง..."
        }
    }
}

/// Observes the levels on its own, so a level tick redraws only the wave.
private struct LiveWave: View {
    @ObservedObject var levels: Levels
    let look: MaiEkWave.Look

    var body: some View {
        MaiEkWave(levels: levels.values, look: look)
            .foregroundStyle(Color(.label))
    }
}
