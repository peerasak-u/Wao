import SwiftUI
import WaoTyping

/// Thai Kedmanee and symbols: the page the keyboard opens on. With Full Access its mic key starts dictation.
struct TypingView: View {
    @ObservedObject var model: KeyboardModel
    let globe: () -> UIView?
    @State private var explaining = false

    var body: some View {
        GeometryReader { geo in
            let screen = model.screenWidth ?? geo.size.width
            let strip = model.typing.stripHeight(width: screen)
            let grid = KeyLayout(width: geo.size.width, screenWidth: screen, typing: model.typing)
            VStack(spacing: 0) {
                let completions = model.completions
                HStack(spacing: 0) {
                    if !completions.isEmpty {
                        if model.pending != nil { TranscribingMark(captioned: false) }
                        SuggestionBar(completions: completions, choose: { model.insert($0.remainder) },
                                      explain: model.hasFullAccess ? nil : { explaining = true })
                    } else if model.pending != nil {
                        TranscribingMark(captioned: true)
                    } else if model.hasFullAccess {
                        Color.clear
                    } else {
                        FullAccessBanner { explaining = true }
                    }
                }
                .frame(height: strip)
                KeyArea(model: model, globe: globe, grid: grid, popupRoom: strip)
            }
        }
        .cursorTracking(model)
        .overlay {
            if explaining {
                FullAccessHelp { explaining = false }
            }
        }
    }
}

/// The Thai and symbol keys with the bottom row, for the typing page and emoji search. In search the keys type into
/// the query (the model routes them), space has no trackpad, return and the emoji key go back to the grid, and the
/// mic is gone.
struct KeyArea: View {
    @ObservedObject var model: KeyboardModel
    let globe: () -> UIView?
    let grid: KeyLayout
    /// How far above the keys the top row's popup may reach.
    let popupRoom: CGFloat
    @State private var pressed: PlacedKey?
    /// The pressed key is being flicked down, so it shows and types its hint.
    @State private var flicking = false

    /// How far down a finger slides from where it landed for the touch to be a flick.
    private static let flickDistance: CGFloat = 15

    var body: some View {
        ZStack(alignment: .topLeading) {
            TouchSurfaceView { event in
                switch event {
                case .press(let point, let from, let interval):
                    // A press comes on every finger move; the keys redraw only when it lands on another key.
                    let flicked = flick(to: point, from: from)
                    let key = flicked ?? model.resolve(point, in: grid, interval: interval)
                    if key != pressed { pressed = key }
                    if (flicked != nil) != flicking { flicking = flicked != nil }
                case .release(let point, let from, let interval):
                    pressed = nil
                    flicking = false
                    if let flicked = flick(to: point, from: from), case .character(let character) = flicked.kind {
                        model.flick(character)
                    } else if case .character(let character) = model.resolve(point, in: grid, interval: interval)?.kind {
                        model.tap(character, at: point, interval: interval, in: grid)
                    }
                case .cancel:
                    pressed = nil
                    flicking = false
                }
            }
            .frame(width: grid.characterArea.width, height: grid.characterArea.height)
            .position(x: grid.characterArea.midX, y: grid.characterArea.midY)
            ForEach(grid.keys) { key in
                keyView(key).placed(key.slot)
            }
            bottomRow
            if grid.board.popups, let pressed, case .character(let character) = pressed.kind {
                KeyPopup(text: model.typing.text(of: character))
                    .frame(width: max(pressed.cap.width * 1.5, 44), height: 50)
                    .position(popupCenter(for: pressed.cap))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: grid.size.width, height: grid.size.height, alignment: .topLeading)
    }

    /// A finger that came down on a key with a hint and slid down off it flicks that key.
    private func flick(to point: CGPoint, from: CGPoint) -> PlacedKey? {
        let dy = point.y - from.y
        guard dy >= Self.flickDistance, dy > abs(point.x - from.x), let key = grid.key(at: from),
              case .character(let character) = key.kind, character.hint(shifted: model.typing.shifted) != nil else { return nil }
        return key
    }

    @ViewBuilder
    private var bottomRow: some View {
        if grid.board == .phone { phoneBottomRow } else { padBottomRow }
    }

    /// iPadOS's row: globe, 123, mic, space, 123, then on the standard keyboard's letters emoji where Apple has ABC, and
    /// the key that hides the keyboard. Without Full Access the mic's room goes to the space bar.
    @ViewBuilder
    private var padBottomRow: some View {
        let mic = model.hasFullAccess && !model.isSearchingEmoji
        let row = grid.padBottomRow(leading: 1 + (model.showsGlobe ? 1 : 0) + (mic ? 1 : 0))
        let icon = grid.padMetrics.map { KeyFont.padIcon($0) } ?? KeyFont.padIcon
        var leading = row.leading[...]
        if model.showsGlobe, let slot = leading.popFirst() {
            Image(systemName: "globe")
                .font(icon)
                .keyLabel()
                .cornered(corner(slot))
                .keyCap(Key.fill, insets: slot.insets)
                .overlay { GlobeKey(make: globe, bare: true).padded(slot.insets) }
                .accessibilityLabel("Next keyboard")
                .placed(slot)
        }
        if let slot = leading.popFirst() {
            pageKey(slot)
        }
        if mic, let slot = leading.popFirst() {
            SpecialKey(systemImage: "mic", font: icon, insets: slot.insets, corner: corner(slot), action: model.micTapped)
                .accessibilityLabel("Dictation")
                .placed(slot)
        }
        SpaceKey(model: model, insets: row.space.insets, trackpad: !model.isSearchingEmoji)
            .placed(row.space)
        pageKey(row.trailing[0])
        if row.trailing.count > 2 {
            SpecialKey(systemImage: "face.smiling", font: icon, insets: row.trailing[1].insets, corner: corner(row.trailing[1]),
                       action: model.showEmoji)
                .accessibilityLabel("Emoji")
                .placed(row.trailing[1])
        }
        if let hide = row.trailing.last {
            SpecialKey(systemImage: "keyboard.chevron.compact.down", font: icon, insets: hide.insets, corner: corner(hide),
                       action: model.dismiss)
                .accessibilityLabel("Hide keyboard")
                .placed(hide)
        }
    }

    private func pageKey(_ slot: KeySlot) -> some View {
        let label = model.typing.pageLabel, corner = corner(slot)
        return SpecialKey(title: label, style: corner == nil ? KeyFont.label(label) : KeyFont.cornerLabel(label), insets: slot.insets,
                          corner: corner) { model.typing.togglePage() }
            .placed(slot)
    }

    /// How the iPhone's labels are set on this system; the iPad keeps iOS 26's.
    private var labelStyle: LabelStyle { grid.phoneMetrics.map(LabelStyle.init) ?? .ios26 }

    private func corner(_ slot: KeySlot) -> KeyCorner? {
        guard let side = grid.corner(of: slot), let metrics = grid.padMetrics else { return nil }
        return KeyCorner(edge: side == .leading ? .leading : .trailing, inset: metrics.corner)
    }

    /// The system keyboard's bottom row as `KeyMetrics.bottomRecipe` orders it: the globe shows where the system asks
    /// for one and the mic with Full Access.
    @ViewBuilder
    private var phoneBottomRow: some View {
        let row = grid.bottomRow(globe: model.showsGlobe, voice: model.hasFullAccess && !model.isSearchingEmoji)
        ForEach(row.leading + row.trailing, id: \.key) { placed in
            bottomKey(placed.key, placed.slot)
        }
        SpaceKey(model: model, insets: row.space.insets, trackpad: !model.isSearchingEmoji)
            .placed(row.space)
        SpecialKey(systemImage: "return.left", font: KeyFont.icon(narrow: false, style: labelStyle), insets: row.enter.insets, action: model.returnKey)
            .accessibilityLabel("Return")
            .placed(row.enter)
    }

    @ViewBuilder
    private func bottomKey(_ key: BottomKey, _ slot: KeySlot) -> some View {
        switch key {
        case .page:
            let label = model.typing.pageLabel
            SpecialKey(title: label, style: KeyFont.label(label, style: labelStyle), insets: slot.insets) {
                model.typing.togglePage()
            }
                .placed(slot)
        case .emoji:
            SpecialKey(systemImage: "face.smiling", font: KeyFont.icon(narrow: false, style: labelStyle), insets: slot.insets, action: model.showEmoji)
                .accessibilityLabel("Emoji")
                .placed(slot)
        case .globe:
            if let size = labelStyle.globe {
                Image(systemName: "globe")
                    .font(.system(size: size, weight: .regular))
                    .keyLabel()
                    .keyCap(Key.fill, insets: slot.insets)
                    .overlay { GlobeKey(make: globe, bare: true).padded(slot.insets) }
                    .accessibilityLabel("Next keyboard")
                    .placed(slot)
            } else {
                GlobeKey(make: globe).padded(slot.insets).placed(slot)
            }
        case .voice:
            SpecialKey(systemImage: "mic", font: KeyFont.icon(narrow: false, style: labelStyle), insets: slot.insets, action: model.micTapped)
                .accessibilityLabel("Dictation")
                .placed(slot)
        }
    }

    @ViewBuilder
    private func keyView(_ key: PlacedKey) -> some View {
        let cap = key.cap.offsetBy(dx: -key.hit.minX, dy: -key.hit.minY)
        let narrow = grid.keys.count > 30
        let icon = grid.padMetrics.map { KeyFont.padIcon($0) } ?? KeyFont.icon(narrow: narrow, style: labelStyle)
        switch key.kind {
        case .character(let character):
            let shifted = model.typing.shifted
            let flicked = flicking && pressed?.id == key.id
            let label = flicked ? character.hint(shifted: shifted) ?? "" : model.typing.text(of: character)
            // Drawn only: the touch surface beneath decides what a touch types.
            Color.clear
                .overlay(alignment: .topLeading) {
                    Group {
                        if let pad = grid.padMetrics, let above = model.typing.stacked(character) {
                            StackedCapLabel(text: label, above: above, metrics: pad.labels)
                        } else if let pad = grid.padMetrics {
                            PadCapLabel(text: label, hint: flicked ? nil : character.hint(shifted: shifted), metrics: pad.labels)
                        } else {
                            CapLabel(text: label, style: labelStyle)
                        }
                    }
                    .keyLabel()
                    .frame(width: cap.width, height: cap.height)
                    .background(pressed?.id == key.id ? Key.pressedFill : Key.fill, in: RoundedRectangle(cornerRadius: Key.cornerRadius))
                    .offset(x: cap.minX, y: cap.minY)
                }
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isKeyboardKey)
                .accessibilityAction { model.type(character) }
        case .shift:
            Group {
                if let label = model.typing.shiftLabel {
                    SpecialKey(title: label, style: KeyFont.label(label, style: labelStyle, shift: true), insets: key.slot.insets,
                               corner: corner(key.slot)) {
                        model.typing.toggleShift()
                    }
                } else {
                    SpecialKey(systemImage: model.typing.shifted ? "shift.fill" : "shift", font: icon, insets: key.slot.insets,
                               corner: corner(key.slot)) {
                        model.typing.toggleShift()
                    }
                    .accessibilityLabel("Shift")
                }
            }
        case .delete:
            DeleteKey(font: icon, insets: key.slot.insets, corner: corner(key.slot), action: model.delete)
        case .enter:
            SpecialKey(systemImage: "return.left", font: icon, insets: key.slot.insets, corner: corner(key.slot), action: model.returnKey)
                .accessibilityLabel("Return")
        case .tab:
            SpecialKey(systemImage: "arrow.right.to.line", font: icon, insets: key.slot.insets, corner: corner(key.slot)) { model.insert("\t") }
                .accessibilityLabel("Tab")
        case .nextKeyboard:
            SpecialKey(title: "abc", style: (.system(size: (grid.padMetrics?.icon ?? 20) * 0.85), 0), insets: key.slot.insets, corner: corner(key.slot),
                       action: model.nextKeyboard)
                .accessibilityLabel("Next keyboard")
        case .emoji:
            SpecialKey(systemImage: "face.smiling", font: icon, insets: key.slot.insets, corner: corner(key.slot), action: model.showEmoji)
                .accessibilityLabel("Emoji")
        }
    }

    /// Sits above the key; on the top row it is pushed down into the room above the keys rather than cut off.
    private func popupCenter(for cap: CGRect) -> CGPoint {
        let halfWidth = max(cap.width * 1.5, 44) / 2
        let x = min(max(cap.midX, halfWidth), grid.size.width - halfWidth)
        let top = max(cap.minY - 46, -popupRoom)
        return CGPoint(x: x, y: top + 25)
    }
}

extension View {
    func placed(_ slot: KeySlot) -> some View {
        frame(width: slot.hit.width, height: slot.hit.height).position(x: slot.hit.midX, y: slot.hit.midY)
    }
}

extension Typing {
    func text(of key: CharacterKey) -> String { key.text(shifted: shifted) }
}

/// Text confirmed with ✓ is still on its way. Alone it is centred across the strip; beside the suggestions it shrinks
/// to a spinner at the leading edge.
private struct TranscribingMark: View {
    let captioned: Bool

    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            if captioned {
                Text("กำลังถอดเสียง")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(.secondaryLabel))
            }
        }
        .padding(.leading, captioned ? 0 : 10)
        .padding(.trailing, captioned ? 0 : 4)
        .frame(maxWidth: captioned ? .infinity : nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("กำลังถอดเสียง")
    }
}

/// Up to three words that finish the one being typed: the likeliest in the middle, as on the system keyboard.
private struct SuggestionBar: View {
    let completions: [Completion]
    let choose: (Completion) -> Void
    /// Without Full Access the bar takes the banner's place, so its way to the help stays at the trailing edge.
    let explain: (() -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array([1, 0, 2].enumerated()), id: \.offset) { position, rank in
                if position > 0 { Divider().frame(height: 22) }
                Group {
                    if rank < completions.count {
                        Button { choose(completions[rank]) } label: {
                            Text(label(completions[rank]))
                                .font(.system(size: 17))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .feedbackOnKeyDown()
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity)
            }
            if let explain {
                Button(action: explain) {
                    Image(systemName: "mic.slash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(.secondaryLabel))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Full Access")
            }
        }
        .padding(.horizontal, 4)
    }

    /// What has been typed already reads fainter than what a tap adds.
    private func label(_ completion: Completion) -> AttributedString {
        var text = AttributedString(completion.word)
        text.foregroundColor = Color(.label)
        let added = completion.remainder.unicodeScalars.count
        let typed = text.unicodeScalars.index(text.unicodeScalars.endIndex, offsetBy: -added)
        text[text.startIndex..<typed].foregroundColor = Color(.secondaryLabel)
        return text
    }
}

private struct FullAccessBanner: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "mic.slash")
                Text("เปิดการเข้าถึงแบบเต็มเพื่อพิมพ์ด้วยเสียง")
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "info.circle")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color(.secondaryLabel))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// There is no reliable way to open Settings from a keyboard, so the path is spelled out.
private struct FullAccessHelp: View {
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("พิมพ์ด้วยเสียงต้องเปิดการเข้าถึงแบบเต็ม")
                .font(.system(size: 17, weight: .semibold))
            Text("การตั้งค่า › ทั่วไป › แป้นพิมพ์ › แป้นพิมพ์ › เว่า › เปิด \"อนุญาตการเข้าถึงแบบเต็ม\"")
                .font(.system(size: 15))
                .fixedSize(horizontal: false, vertical: true)
            Text("แป้นพิมพ์ใช้สิทธิ์นี้เพื่อส่งเสียงไปถอดความในแอปเว่าบนเครื่องนี้ ระหว่างนี้พิมพ์ด้วยแป้นได้ตามปกติ")
                .font(.system(size: 13))
                .foregroundStyle(Color(.secondaryLabel))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text("แตะเพื่อกลับไปพิมพ์")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(.secondaryLabel))
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Color(.label))
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.systemGray5), in: RoundedRectangle(cornerRadius: 12))
        .padding(4)
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
    }
}
