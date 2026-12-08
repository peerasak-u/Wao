import CoreGraphics
@testable import WaoTyping
import XCTest

final class PadLayoutTests: XCTestCase {
    private let widths: [CGFloat] = [744, 820, 834, 1180, 1210]

    private func layout(_ width: CGFloat, _ page: Typing.Page = .letters) -> KeyLayout {
        var typing = Typing(board: .pad)
        if page == .numbers { typing.togglePage() }
        return KeyLayout(width: width, typing: typing)
    }

    private func row(_ layout: KeyLayout, _ r: Int) -> [PlacedKey] {
        layout.keys.filter { $0.id.hasPrefix("\(r).") }.sorted { $0.cap.minX < $1.cap.minX }
    }

    /// The caps tools/keyboard_parity.py found on the iPad's own Thai keyboard, as x and width in points, the y of
    /// each row relative to the first.
    func testCapsSitWhereTheSystemKeyboardDrawsThem() {
        let measured: [(CGFloat, Typing.Page, Int, [(CGFloat, CGFloat)])] = [
            (834, .letters, 0, [(9, 52.5), (71.5, 52.5), (694.5, 52.5), (757, 68)]),
            (834, .letters, 1, [(24.5, 52.5), (710.5, 52.5)]),
            (834, .letters, 2, [(40, 52.5), (663.5, 52.5), (726, 99)]),
            (834, .letters, 3, [(9, 60), (79, 52.5), (702.5, 52.5), (765, 60)]),
            (744, .letters, 0, [(6, 44), (623.5, 44.5), (680, 58)]),
            (744, .letters, 2, [(34, 44), (651.5, 86.5)]),
            (744, .letters, 3, [(6, 51), (69, 44.5), (687, 51)]),
            (744, .numbers, 3, [(69, 44.5), (125.5, 44)]),
        ]
        for (width, page, r, expected) in measured {
            let caps = row(layout(width, page), r).map(\.cap)
            for (x, w) in expected {
                let cap = caps.min { abs($0.minX - x) < abs($1.minX - x) }!
                XCTAssertEqual(cap.minX, x, accuracy: 1, "x of the cap near \(x), row \(r) at \(width)")
                XCTAssertEqual(cap.width, w, accuracy: 1, "width of the cap near \(x), row \(r) at \(width)")
            }
        }
        let tops = (0..<4).map { row(layout(834), $0)[0].cap.minY }
        for (top, expected) in zip(tops, [0, 51.5, 103, 155] as [CGFloat]) {
            XCTAssertEqual(top - tops[0], expected, accuracy: 0.5)
        }
    }

    func testRowsHaveTheSystemKeyboardsKeysAndReachItsMargins() {
        for width in widths {
            let metrics = PadMetrics(width: width)
            let letters = layout(width)
            XCTAssertEqual((0..<4).map { row(letters, $0).count }, [13, 12, 12, 13], "\(width)")
            XCTAssertEqual(row(letters, 0).last?.kind, .delete)
            XCTAssertEqual(row(letters, 2).last?.kind, .enter)
            XCTAssertEqual(row(letters, 3).first?.kind, .shift)
            XCTAssertEqual(row(letters, 3).last?.kind, .shift)
            let pitch = metrics.pitch(width: width)
            for (r, indent) in [(0, 0), (1, 0.25), (2, 0.5)] as [(Int, CGFloat)] {
                XCTAssertEqual(row(letters, r).first!.cap.minX, metrics.margin + indent * pitch, accuracy: 1e-9, "row \(r) at \(width)")
            }
            for r in [0, 2, 3] {
                XCTAssertEqual(row(letters, r).last!.cap.maxX, width - metrics.margin, accuracy: 1e-9, "row \(r) at \(width)")
            }
            XCTAssertEqual(row(letters, 3).first!.cap.width, row(letters, 3).last!.cap.width, accuracy: 1e-9)
            let numbers = layout(width, .numbers)
            let last = row(numbers, 3)
            XCTAssertEqual(last.count, 11)
            XCTAssertEqual((last.first!.cap.minX + last.last!.cap.maxX) / 2, width / 2, accuracy: 1e-9)
        }
    }

    func testTheHitAreasTileTheViewWithoutGapsOrOverlaps() {
        for width in widths {
            for page in [Typing.Page.letters, .numbers] {
                let layout = layout(width, page)
                let bottom = layout.padBottomRow(leading: 3)
                let slots = layout.keys.map(\.slot) + bottom.leading + [bottom.space] + bottom.trailing
                for slot in slots { XCTAssertTrue(slot.hit.contains(slot.cap)) }
                for y in stride(from: 0.0, to: layout.size.height, by: 2.3) {
                    for x in stride(from: 0.0, to: width, by: 1.7) {
                        let point = CGPoint(x: x, y: y)
                        XCTAssertEqual(slots.filter { $0.hit.contains(point) }.count, 1, "(\(x), \(y)) at \(width)")
                    }
                }
            }
        }
    }

    /// globe · .?123 · mic · space · .?123 · abc · hide on the letters, and the numbers page's two keys right of the
    /// space bar where Apple's undo and redo end, measured.
    func testTheBottomRowSitsWhereTheSystemKeyboardDrawsIt() {
        let measured: [(CGFloat, Typing.Page, [(CGFloat, CGFloat)])] = [
            (834, .letters, [(9, 65), (84, 64.5), (158.5, 64), (232.5, 370), (612.5, 64.5), (687, 64), (761, 64)]),
            (834, .numbers, [(9, 65), (84, 64.5), (158.5, 64), (232.5, 414), (656.5, 79.5), (746, 79)]),
            (744, .letters, [(6, 50), (68, 57), (137, 57), (206, 346), (564, 50), (626, 50), (688, 50)]),
            (1210, .letters, [(15, 89.5), (118.5, 87.5), (220, 87.5), (321.5, 568.5), (904, 87.5), (1005.5, 88), (1107.5, 87.5)]),
            (1210, .numbers, [(15, 89.5), (118.5, 87.5), (220, 87.5), (321.5, 628.5), (964, 108.5), (1086.5, 108.5)]),
        ]
        for (width, page, expected) in measured {
            let bottom = layout(width, page).padBottomRow(leading: 3)
            let caps = bottom.leading.map(\.cap) + [bottom.space.cap] + bottom.trailing.map(\.cap)
            XCTAssertEqual(caps.count, expected.count)
            for (cap, (x, w)) in zip(caps, expected) {
                XCTAssertEqual(cap.minX, x, accuracy: 1, "\(width) \(page)")
                XCTAssertEqual(cap.width, w, accuracy: 1, "\(width) \(page)")
            }
        }
        let space = layout(834).padBottomRow(leading: 3).space.cap
        XCTAssertEqual(space.minY - row(layout(834), 3)[0].cap.minY, 51.5, accuracy: 0.5)
        XCTAssertEqual(layout(834).size.height - space.maxY, PadMetrics(width: 834).bottom, accuracy: 1e-9)
    }

    func testAKeyShowsTheNextLayerUpAndAFlickTypesIt() {
        var typing = Typing(board: .pad)
        let ko = typing.rows[2][2]
        XCTAssertEqual(ko.hint(shifted: false), "ฏ")
        XCTAssertEqual(ko.hint(shifted: true), "¥")
        XCTAssertNil(typing.rows[0][0].hint(shifted: true), "+ over + shows nothing")
        typing.toggleShift()
        XCTAssertEqual(typing.flick(ko), "¥")
        XCTAssertFalse(typing.shifted)
        XCTAssertEqual(typing.flick(ko), "ฏ")
        typing.togglePage()
        XCTAssertEqual(typing.rows[2][2].output, "¥")
        XCTAssertNil(typing.rows[2][2].hint(shifted: false))
        XCTAssertNil(Typing().rows[2][2].hint(shifted: false), "the iPhone has no hints")
    }

    func testTheIPadLettersCoverTheThaiAlphabet() {
        let typed = Set(Typing(board: .pad).rows.joined().flatMap { [$0.output, $0.shifted] })
        let consonants = (0x0E01...0x0E2E).compactMap { Unicode.Scalar($0).map { String($0) } }
        XCTAssertEqual(consonants.filter { !typed.contains($0) }, [])
    }

    /// The keyboard's height is the strip plus what the layout lays, on every page.
    func testTheBoardsHeightHoldsTheLayout() {
        for width in widths {
            for page in [Typing.Page.letters, .numbers] {
                XCTAssertEqual(layout(width, page).size.height + Board.pad.stripHeight(width: width), Board.pad.height(width: width), accuracy: 1e-9)
            }
        }
        XCTAssertEqual(Board.phone.height(width: 390), KeyMetrics(width: 390).height)
    }
}
