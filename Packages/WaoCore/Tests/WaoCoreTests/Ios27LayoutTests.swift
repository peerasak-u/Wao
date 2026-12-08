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
            let bottom = layout(page).bottomRow(leading: 2)
            XCTAssertEqual(bottom.leading[0].cap.minX, 6.7, accuracy: 0.5)
            XCTAssertEqual(bottom.leading[0].cap.width, 43.3, accuracy: 0.5)
            XCTAssertEqual(bottom.leading[1].cap.minX, 56.0, accuracy: 0.5)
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
            XCTAssertEqual(grid.bottomRow(leading: 2).space.cap.maxY, grid.size.height, accuracy: 1e-9)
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

    func testTheTestsRunWithIos26() {
        XCTAssertEqual(OSGeneration.current, .ios26)
    }
}
