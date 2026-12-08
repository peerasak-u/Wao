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

/// The 13-inch iPad's own Thai keyboard (layout C), measured with tools/keyboard_parity.py on the iPad Pro 13-inch
/// (iPadOS 26.5) at 1032 pt (portrait) and 1376 pt (landscape).
final class LargePadLayoutTests: XCTestCase {
    private func layout(_ width: CGFloat, _ page: Typing.Page = .letters) -> KeyLayout {
        var typing = Typing(board: .largePad)
        if page == .numbers { typing.togglePage() }
        return KeyLayout(width: width, typing: typing)
    }

    private func row(_ layout: KeyLayout, _ r: Int) -> [PlacedKey] {
        layout.keys.filter { $0.id.hasPrefix("\(r).") }.sorted { $0.cap.minX < $1.cap.minX }
    }

    func testTheBoardFollowsTheDeviceNotTheWidth() {
        let iPad13 = CGSize(width: 1032, height: 1376), iPad11 = CGSize(width: 834, height: 1210)
        XCTAssertEqual(Board(pad: true, screen: iPad13, width: 1032), .largePad)
        XCTAssertEqual(Board(pad: true, screen: CGSize(width: 1376, height: 1032), width: 1376), .largePad)
        XCTAssertEqual(Board(pad: true, screen: CGSize(width: 1024, height: 1366), width: 1024), .largePad, "12.9-inch and 13-inch Air")
        XCTAssertEqual(Board(pad: true, screen: CGSize(width: 1210, height: 834), width: 1210), .pad, "an 11-inch in landscape is wider than a 13-inch in portrait")
        XCTAssertEqual(Board(pad: true, screen: iPad11, width: 834), .pad)
        XCTAssertEqual(Board(pad: true, screen: CGSize(width: 744, height: 1133), width: 744), .pad)
        XCTAssertEqual(Board(pad: true, screen: iPad13, width: 320), .phone, "the floating keyboard")
        XCTAssertEqual(Board(pad: false, screen: CGSize(width: 440, height: 956), width: 440), .phone)
    }

    /// x and width of every cap in each row, in points.
    func testCapsSitWhereTheSystemKeyboardDrawsThem() {
        func keys(_ n: Int, from x: CGFloat, pitch: CGFloat, width: CGFloat) -> [(CGFloat, CGFloat)] {
            (0..<n).map { (x + CGFloat($0) * pitch, width) }
        }
        let p = 70.958, l = 94.65
        let measured: [(CGFloat, Typing.Page, Int, [(CGFloat, CGFloat)])] = [
            (1032, .letters, 0, keys(13, from: 3.5, pitch: p, width: 64) + [(926, 102.5)]),
            (1032, .letters, 1, [(3.5, 102.5)] + keys(13, from: 113, pitch: p, width: 64)),
            (1032, .letters, 2, [(3.5, 118.5)] + keys(11, from: 129, pitch: p, width: 64) + [(910, 118.5)]),
            (1032, .letters, 3, [(3.5, 154)] + keys(10, from: 164.5, pitch: p, width: 64) + [(874.5, 154)]),
            (1032, .numbers, 2, [(3.5, 118.5)] + keys(11, from: 129, pitch: p, width: 64) + [(910, 118.5)]),
            (1032, .numbers, 3, keys(9, from: 235.5, pitch: p, width: 64)),
            (1376, .letters, 0, keys(13, from: 5, pitch: l, width: 84.5) + [(1235.5, 135.5)]),
            (1376, .letters, 1, [(5, 135.5)] + keys(13, from: 150.5, pitch: l, width: 84.5)),
            (1376, .letters, 2, [(5, 157.5)] + keys(11, from: 172.5, pitch: l, width: 84.5) + [(1213.5, 157.5)]),
            (1376, .letters, 3, [(5, 205)] + keys(10, from: 219.7, pitch: l, width: 84.5) + [(1166, 205)]),
            (1376, .numbers, 3, keys(9, from: 314.5, pitch: l, width: 84.5)),
        ]
        for (width, page, r, expected) in measured {
            let caps = row(layout(width, page), r).map(\.cap)
            XCTAssertEqual(caps.count, expected.count, "row \(r) at \(width), \(page)")
            for (cap, (x, w)) in zip(caps, expected) {
                XCTAssertEqual(cap.minX, x, accuracy: 0.5, "x of the cap near \(x), row \(r) at \(width), \(page)")
                XCTAssertEqual(cap.width, w, accuracy: 0.5, "width of the cap near \(x), row \(r) at \(width), \(page)")
            }
        }
        for (width, pitch, height) in [(1032, 65, 58), (1376, 84, 75)] as [(CGFloat, CGFloat, CGFloat)] {
            let tops = (0..<4).map { row(layout(width), $0)[0].cap.minY }
            XCTAssertEqual(row(layout(width), 0)[0].cap.height, height)
            for (r, top) in tops.enumerated() { XCTAssertEqual(top - tops[0], CGFloat(r) * pitch, accuracy: 1e-9) }
            let space = layout(width).padBottomRow(leading: 3).space.cap
            XCTAssertEqual(space.minY - tops[0], 4 * pitch, accuracy: 1e-9)
        }
    }

    /// globe · .?123 · mic · space · .?123 · hide, on both pages.
    func testTheBottomRowSitsWhereTheSystemKeyboardDrawsIt() {
        let measured: [(CGFloat, [(CGFloat, CGFloat)])] = [
            (1032, [(3.5, 89), (99.5, 89), (195.5, 89), (291.5, 447.5), (746, 138), (891, 137.5)]),
            (1376, [(5, 117.5), (132.5, 118), (260.5, 117.5), (388, 598.5), (996.5, 182), (1188.5, 182.5)]),
        ]
        for (width, expected) in measured {
            for page in [Typing.Page.letters, .numbers] {
                let bottom = layout(width, page).padBottomRow(leading: 3)
                let caps = bottom.leading.map(\.cap) + [bottom.space.cap] + bottom.trailing.map(\.cap)
                XCTAssertEqual(caps.count, expected.count)
                for (cap, (x, w)) in zip(caps, expected) {
                    XCTAssertEqual(cap.minX, x, accuracy: 0.5, "\(width) \(page)")
                    XCTAssertEqual(cap.width, w, accuracy: 0.5, "\(width) \(page)")
                }
            }
        }
    }

    func testRowsCarryTheSystemKeyboardsKeys() {
        let letters = layout(1032)
        XCTAssertEqual(row(letters, 0).last?.kind, .delete)
        XCTAssertEqual(row(letters, 1).first?.kind, .tab)
        XCTAssertEqual(row(letters, 2).first?.kind, .nextKeyboard)
        XCTAssertEqual(row(letters, 2).last?.kind, .enter)
        XCTAssertEqual(row(letters, 3).first?.kind, .shift)
        XCTAssertEqual(row(letters, 3).last?.kind, .shift)
        func text(_ key: PlacedKey, shifted: Bool = false) -> String? {
            if case .character(let c) = key.kind { c.text(shifted: shifted) } else { nil }
        }
        XCTAssertEqual(row(letters, 0).compactMap { text($0) }.joined(separator: " "), "- ๅ / _ ภ ถ ุ ึ ค ต จ ข ช")
        XCTAssertEqual(row(letters, 0).compactMap { text($0, shifted: true) }.prefix(3), ["%", "+", "๑"])
        XCTAssertEqual(row(letters, 1).compactMap { text($0) }.last, "ฃ")
        XCTAssertEqual(row(letters, 1).compactMap { text($0, shifted: true) }.last, "ฅ")
        XCTAssertEqual(row(letters, 3).compactMap { text($0) }.count, 10)

        let numbers = layout(1032, .numbers)
        XCTAssertEqual(row(numbers, 0).compactMap { text($0) }.joined(separator: " "), "` 1 2 3 4 5 6 7 8 9 0 < >")
        XCTAssertEqual(row(numbers, 1).first?.kind, .tab)
        XCTAssertEqual(row(numbers, 2).first?.kind, .emoji, "where Apple has undo")
        XCTAssertEqual(row(numbers, 3).compactMap { text($0) }.joined(separator: " "), "… . , ? ! ' \" _ $")
        XCTAssertEqual(row(numbers, 3).count, 9, "no shift: Apple has a greyed redo and an empty slot")
    }

    /// No grey third layer, so no flicks; only the - % key shows its shifted character, above its own.
    func testOnlyTheDashKeyShowsItsShiftedCharacter() {
        var typing = Typing(board: .largePad)
        let keys = typing.rows.joined()
        XCTAssertTrue(keys.allSatisfy { $0.hint(shifted: false) == nil && $0.hint(shifted: true) == nil })
        XCTAssertEqual(keys.compactMap { typing.stacked($0) }, ["%"])
        typing.toggleShift()
        XCTAssertNil(typing.stacked(typing.rows[0][0]))
    }

    func testTheLettersCoverTheThaiAlphabet() {
        let typed = Set(Typing(board: .largePad).rows.joined().flatMap { [$0.output, $0.shifted] })
        let consonants = (0x0E01...0x0E2E).compactMap { Unicode.Scalar($0).map { String($0) } }
        XCTAssertEqual(consonants.filter { !typed.contains($0) }, [])
    }

    func testTheHitAreasTileTheViewWithoutGapsOrOverlaps() {
        for width in [1024, 1032, 1366, 1376] as [CGFloat] {
            for page in [Typing.Page.letters, .numbers] {
                let layout = layout(width, page)
                let bottom = layout.padBottomRow(leading: 3)
                let slots = layout.keys.map(\.slot) + bottom.leading + [bottom.space] + bottom.trailing
                for slot in slots { XCTAssertTrue(slot.hit.contains(slot.cap)) }
                for y in stride(from: 0.0, to: layout.size.height, by: 2.3) {
                    for x in stride(from: 0.0, to: width, by: 1.7) {
                        XCTAssertEqual(slots.filter { $0.hit.contains(CGPoint(x: x, y: y)) }.count, 1, "(\(x), \(y)) at \(width)")
                    }
                }
                XCTAssertEqual(layout.size.height + Board.largePad.stripHeight(width: width), Board.largePad.height(width: width), accuracy: 1e-9)
            }
        }
    }
}
