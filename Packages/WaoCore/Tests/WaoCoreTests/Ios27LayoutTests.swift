import CoreGraphics
@testable import WaoTyping
import XCTest

/// iOS 27's iPhone keyboard, as tools/keyboard_parity.py measured it on an iPhone 18 Pro (402 pt).
final class Ios27LayoutTests: XCTestCase {
    private func typing(_ page: Typing.Page) -> Typing {
        var typing = Typing(generation: .ios27)
        if page == .numbers { typing.togglePage() }
        return typing
    }

    private func layout(_ page: Typing.Page, width: CGFloat = 402) -> KeyLayout {
        KeyLayout(width: width, typing: typing(page))
    }

    private func row(_ layout: KeyLayout, _ r: Int) -> [CGRect] {
        let y = layout.keys.first { $0.id == "\(r).0" }!.cap.midY
        return layout.keys.filter { $0.cap.midY == y }.map(\.cap).sorted { $0.minX < $1.minX }
    }

    /// Screen points: Apple's caps start 51 pt below the panel, which iOS 27 starts 16.67 pt above our view.
    private func screen(_ cap: CGRect, _ page: Typing.Page) -> CGRect {
        cap.offsetBy(dx: 0, dy: typing(page).stripHeight(width: 402))
    }

    func testTheCapsSitWhereTheSystemKeyboardDrawsThem() {
        // x, width per cap; the row's top below the top of our view.
        let letters = row(layout(.letters), 0)
        for (cap, x) in zip(letters, [6.7, 39.3, 72.3, 105.3, 138.3, 171.0, 204.0, 237.0, 270.0, 302.7, 335.7, 368.7]) {
            XCTAssertEqual(cap.minX, x, accuracy: 0.5)
            XCTAssertEqual(cap.width, 26.9, accuracy: 0.5)
            XCTAssertEqual(cap.height, 37.3, accuracy: 0.5)
        }
        let numbers = row(layout(.numbers), 0)
        for (cap, x) in zip(numbers, [6.7, 46.0, 85.7, 125.0, 164.7, 204.0, 243.7, 283.0, 322.7, 362.0]) {
            XCTAssertEqual(cap.minX, x, accuracy: 0.5)
            XCTAssertEqual(cap.width, 33.5, accuracy: 0.5)
            XCTAssertEqual(cap.height, 43.0, accuracy: 0.5)
        }
        // Apple's rows, top of the first cap to the top of each next, on the letters and numbers pages.
        let tops = (0..<4).map { row(layout(.letters), $0)[0].minY }
        for (a, b) in zip(tops, tops.dropFirst()) { XCTAssertEqual(b - a, 43.2, accuracy: 0.5) }
        let numberTops = (0..<3).map { row(layout(.numbers), $0)[0].minY }
        for (a, b) in zip(numberTops, numberTops.dropFirst()) { XCTAssertEqual(b - a, 54.0, accuracy: 0.5) }
        XCTAssertEqual(screen(letters[0], .letters).minY, 51 - 16.67, accuracy: 0.5)
        XCTAssertEqual(screen(numbers[0], .numbers).minY, 51 - 16.67, accuracy: 0.5)
    }

    func testTheBottomRowSitsWhereTheSystemKeyboardDrawsIt() {
        for page in [Typing.Page.letters, .numbers] {
            let bottom = layout(page).bottomRow()
            XCTAssertEqual(bottom.leading[0].slot.cap.minX, 6.7, accuracy: 0.5)
            XCTAssertEqual(bottom.leading[0].slot.cap.width, 43.3, accuracy: 0.5)
            XCTAssertEqual(bottom.leading[1].slot.cap.minX, 56.0, accuracy: 0.5)
            XCTAssertEqual(bottom.space.cap.minX, 105.3, accuracy: 0.5)
            XCTAssertEqual(bottom.space.cap.width, 191.3, accuracy: 0.5)
            XCTAssertEqual(bottom.enter.cap.minX, 302.7, accuracy: 0.5)
            XCTAssertEqual(bottom.enter.cap.width, 93.0, accuracy: 0.5)
        }
    }

    /// iOS 27 keeps the bottom row put and fits the panel to the page: the numbers page, with four rows and wider
    /// gaps between them, is 5 pt shorter, and its lowest caps still reach the bottom of the keyboard.
    func testTheKeyboardFitsEachPage() {
        XCTAssertEqual(typing(.letters).height(width: 402), 244.33, accuracy: 0.01)
        XCTAssertEqual(typing(.numbers).height(width: 402), 239.33, accuracy: 0.01)
        for page in [Typing.Page.letters, .numbers] {
            let grid = layout(page)
            XCTAssertEqual(grid.bottomRow().space.cap.maxY, grid.size.height, accuracy: 1e-9)
            XCTAssertEqual(grid.size.height + typing(page).stripHeight(width: 402), typing(page).height(width: 402), accuracy: 1e-9)
        }
    }

    func testIos26KeepsOneHeightForEveryPage() {
        var typing = Typing(generation: .ios26)
        let letters = typing.height(width: 402)
        typing.togglePage()
        XCTAssertEqual(typing.height(width: 402), letters)
        XCTAssertEqual(letters, 245)
    }

    func testIos27TypesAnUnderscoreAndAYen() {
        XCTAssertEqual(typing(.letters).rows[0][2].output, "_")
        XCTAssertEqual(typing(.numbers).rows[1][8].shifted, "¥")
        XCTAssertEqual(Typing(generation: .ios26).rows[0][2].output, "-")
        var numbers26 = Typing(generation: .ios26)
        numbers26.togglePage()
        XCTAssertEqual(numbers26.rows[1][8].shifted, "£")
        XCTAssertEqual(typing(.letters).rows.joined().map(\.shifted), Typing(generation: .ios26).rows.joined().map(\.shifted))
    }

    /// Apple's caps on the iPhone Duo, folded (466 pt) and unfolded (669 pt), measured the same way: x and width per
    /// cap of a row, the cap height and the pitch from one row's top to the next.
    func testTheDuoCapsSitWhereTheSystemKeyboardDrawsThem() {
        let cases: [(width: CGFloat, page: Typing.Page, r: Int, xs: [CGFloat], w: CGFloat, h: CGFloat, pitch: CGFloat)] = [
            (466, .letters, 2, [6.7, 44.7, 83.0, 121.3, 159.7, 197.7, 236.0, 274.3, 312.7, 350.7, 389.0, 427.3], 32.2, 38.8, 44.8),
            (669, .letters, 2, [18, 71.3, 124.7, 177.7, 231.0, 284.3, 337.7, 390.7, 444.0, 497.3, 550.7, 603.7], 47.3, 41.8, 47.8),
            (669, .numbers, 0, [18, 82.3, 146.3, 210.7, 274.7, 339.0, 403.3, 467.3, 531.7, 595.7], 55.3, 45.8, 59.8),
        ]
        for c in cases {
            let grid = layout(c.page, width: c.width)
            let caps = row(grid, c.r)
            XCTAssertEqual(caps.count, c.xs.count)
            for (cap, x) in zip(caps, c.xs) {
                XCTAssertEqual(cap.minX, x, accuracy: 0.5, "\(c.width) \(c.page)")
                XCTAssertEqual(cap.width, c.w, accuracy: 0.5, "\(c.width) \(c.page)")
                XCTAssertEqual(cap.height, c.h, accuracy: 0.5, "\(c.width) \(c.page)")
            }
            XCTAssertEqual(row(grid, c.r + 1)[0].minY - caps[0].minY, c.pitch, accuracy: 0.5, "\(c.width) \(c.page)")
        }
        // The unfolded numbers page's shift row: its special keys and five wider keys between them.
        let shiftRow = row(layout(.numbers, width: 669), 2)
        for (cap, (x, w)) in zip(shiftRow, [(18.0, 74.3), (114.3, 81.0), (204.3, 80.7), (294.0, 81.0), (384.0, 80.7), (473.7, 81.0), (576.7, 74.3)]) {
            XCTAssertEqual(cap.minX, x, accuracy: 0.5)
            XCTAssertEqual(cap.width, w, accuracy: 0.5)
        }
    }

    /// The Duo's bottom row: 123, globe and emoji, the space bar, the voice key and return.
    func testTheDuoBottomRowSitsWhereTheSystemKeyboardDrawsIt() {
        let cases: [(width: CGFloat, page: Typing.Page, keys: [(CGFloat, CGFloat)])] = [
            (466, .letters, [(6.7, 39.7), (52.3, 40), (98.3, 40), (144.3, 200.3), (350.7, 40), (396.7, 63)]),
            (669, .letters, [(18, 53.7), (77.7, 53.7), (137.3, 53.7), (197.0, 304.7), (507.7, 53.7), (567.3, 83.7)]),
            (669, .numbers, [(18, 51), (78, 51), (138, 51), (198, 303), (510, 51), (570, 81)]),
        ]
        for c in cases {
            let bottom = layout(c.page, width: c.width).bottomRow(globe: true, voice: true)
            XCTAssertEqual(bottom.leading.map(\.key), [.page, .globe, .emoji])
            XCTAssertEqual(bottom.trailing.map(\.key), [.voice])
            let caps = bottom.leading.map(\.slot.cap) + [bottom.space.cap] + bottom.trailing.map(\.slot.cap) + [bottom.enter.cap]
            for (cap, (x, w)) in zip(caps, c.keys) {
                XCTAssertEqual(cap.minX, x, accuracy: 0.5, "\(c.width) \(c.page)")
                XCTAssertEqual(cap.width, w, accuracy: 0.5, "\(c.width) \(c.page)")
            }
            // Without Full Access there is no voice key, and the space bar runs on to return.
            let plain = layout(c.page, width: c.width).bottomRow(globe: true, voice: false)
            XCTAssertTrue(plain.trailing.isEmpty)
            XCTAssertEqual(plain.enter.cap, bottom.enter.cap)
            XCTAssertEqual(plain.space.cap.minX, bottom.space.cap.minX, accuracy: 1e-9)
            XCTAssertEqual(plain.space.cap.maxX, bottom.trailing[0].slot.cap.maxX, accuracy: 1e-9)
        }
    }

    /// On the Duo iOS 27 draws 11 pt of panel above our view, and Apple's bottom row ends 7 pt (folded) or 3 pt
    /// (unfolded) above the view's bottom. Apple's panel, measured: 370 and 374.7 folded, 594 and 602 unfolded, on
    /// the Thai letters and numbers pages; the bottom row ends at 639 and 878.
    func testTheDuoPanelMatchesTheSystemKeyboard() {
        for (width, screenBottom, below, letters, numbers) in [(CGFloat(466), CGFloat(646), CGFloat(7), CGFloat(370), CGFloat(374.7)),
                                                              (669, 881, 3, 594, 602)] {
            for (page, top) in [(Typing.Page.letters, letters), (.numbers, numbers)] {
                let panelTop = screenBottom - typing(page).height(width: width) - 11
                XCTAssertEqual(panelTop, top, accuracy: 0.5, "\(width) \(page)")
                let grid = layout(page, width: width)
                XCTAssertEqual(grid.size.height - grid.bottomRow(globe: true).space.cap.maxY, below, accuracy: 1e-9)
                XCTAssertEqual(row(grid, 0)[0].minY + typing(page).stripHeight(width: width) + 11, 51, accuracy: 0.5)
            }
        }
    }

    /// On iOS 26 the globe and voice keys still join 123 and emoji on the left.
    func testIos26KeepsEveryBottomKeyLeftOfTheSpaceBar() {
        let bottom = KeyLayout(width: 390, typing: Typing(generation: .ios26)).bottomRow(globe: true, voice: true)
        XCTAssertEqual(bottom.leading.map(\.key), [.page, .emoji, .globe, .voice])
        XCTAssertTrue(bottom.trailing.isEmpty)
    }

    func testTheTestsRunWithIos26() {
        XCTAssertEqual(OSGeneration.current, .ios26)
    }
}
