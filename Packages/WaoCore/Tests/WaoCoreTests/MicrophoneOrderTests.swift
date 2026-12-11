import Foundation
import WaoCore
import XCTest

final class MicrophoneOrderTests: XCTestCase {
    let builtIn = Microphone(id: "BuiltInMicrophoneDevice", name: "MacBook Pro Microphone")
    let usb = Microphone(id: "AppleUSBAudioEngine:BY-V10", name: "BY-V10")
    let phone = Microphone(id: "iPhoneMic", name: "Oxymnd1us Microphone")

    func testANewOrderUsesTheSystemDefaultWhateverIsConnected() {
        var order = MicrophoneOrder()
        order.remember([builtIn, usb])
        XCTAssertEqual(order.entries, [.systemDefault, .device(builtIn), .device(usb)])
        XCTAssertEqual(order.choice(connected: [builtIn.id, usb.id]), .systemDefault)
    }

    func testTheFirstConnectedDeviceAboveTheSystemDefaultWins() {
        let order = MicrophoneOrder(entries: [.device(phone), .device(usb), .systemDefault, .device(builtIn)])
        XCTAssertEqual(order.choice(connected: [builtIn.id, usb.id]), .device(usb))
        XCTAssertEqual(order.choice(connected: [builtIn.id, usb.id, phone.id]), .device(phone))
        XCTAssertEqual(order.choice(connected: [builtIn.id]), .systemDefault)
    }

    func testANewlyPluggedInDeviceLandsLastAndDoesNotTakeOver() {
        var order = MicrophoneOrder(entries: [.device(builtIn), .systemDefault])
        order.remember([builtIn, usb])
        XCTAssertEqual(order.entries, [.device(builtIn), .systemDefault, .device(usb)])
        XCTAssertEqual(order.choice(connected: [builtIn.id, usb.id]), .device(builtIn))
    }

    func testRememberKeepsThePlaceAndRefreshesTheName() {
        var order = MicrophoneOrder(entries: [.device(usb), .systemDefault])
        let renamed = Microphone(id: usb.id, name: "BY-V10 (USB)")
        order.remember([renamed])
        XCTAssertEqual(order.entries, [.device(renamed), .systemDefault])
    }

    func testForgetNeverRemovesTheSystemDefault() {
        var order = MicrophoneOrder(entries: [.device(usb), .systemDefault, .device(builtIn)])
        order.forget(id: usb.id)
        XCTAssertEqual(order.entries, [.systemDefault, .device(builtIn)])
    }

    func testAForgottenDeviceThatComesBackIsAppendedAtTheEnd() {
        var order = MicrophoneOrder(entries: [.device(usb), .systemDefault, .device(builtIn)])
        order.forget(id: usb.id)
        order.remember([builtIn, usb])
        XCTAssertEqual(order.entries, [.systemDefault, .device(builtIn), .device(usb)])
    }

    func testMoveFollowsSwiftUIOnMoveOffsets() {
        var down = MicrophoneOrder(entries: [.systemDefault, .device(builtIn), .device(usb)])
        down.move(fromOffsets: [0], toOffset: 3)
        XCTAssertEqual(down.entries, [.device(builtIn), .device(usb), .systemDefault])

        var up = MicrophoneOrder(entries: [.systemDefault, .device(builtIn), .device(usb)])
        up.move(fromOffsets: [2], toOffset: 0)
        XCTAssertEqual(up.entries, [.device(usb), .systemDefault, .device(builtIn)])

        var middle = MicrophoneOrder(entries: [.systemDefault, .device(builtIn), .device(usb)])
        middle.move(fromOffsets: [0], toOffset: 2)
        XCTAssertEqual(middle.entries, [.device(builtIn), .systemDefault, .device(usb)])
    }

    func testMoveUpAndDownStopAtTheEnds() {
        var order = MicrophoneOrder(entries: [.systemDefault, .device(builtIn)])
        order.moveUp(at: 1)
        XCTAssertEqual(order.entries, [.device(builtIn), .systemDefault])
        order.moveUp(at: 0)
        XCTAssertEqual(order.entries, [.device(builtIn), .systemDefault])
        order.moveDown(at: 0)
        XCTAssertEqual(order.entries, [.systemDefault, .device(builtIn)])
        order.moveDown(at: 1)
        XCTAssertEqual(order.entries, [.systemDefault, .device(builtIn)])
    }

    func testThereIsAlwaysExactlyOneSystemDefaultAndEachDeviceOnce() {
        XCTAssertEqual(MicrophoneOrder(entries: [.device(usb)]).entries, [.systemDefault, .device(usb)])
        XCTAssertEqual(
            MicrophoneOrder(entries: [.device(usb), .systemDefault, .device(usb), .systemDefault]).entries,
            [.device(usb), .systemDefault])
        XCTAssertEqual(MicrophoneOrder(entries: []).entries, [.systemDefault])
    }

    func testTheOrderSurvivesARoundTripThroughJSON() throws {
        let order = MicrophoneOrder(entries: [.device(usb), .systemDefault, .device(builtIn)])
        let decoded = try JSONDecoder().decode(MicrophoneOrder.self, from: JSONEncoder().encode(order))
        XCTAssertEqual(decoded, order)
    }

    func testDecodingADamagedListStillHasOneSystemDefault() throws {
        let json = Data(#"[{"id":"a","name":"A"},null,null]"#.utf8)
        let decoded = try JSONDecoder().decode(MicrophoneOrder.self, from: json)
        XCTAssertEqual(decoded.entries, [.device(Microphone(id: "a", name: "A")), .systemDefault])
        let none = try JSONDecoder().decode(MicrophoneOrder.self, from: Data(#"[{"id":"a","name":"A"}]"#.utf8))
        XCTAssertEqual(none.entries, [.systemDefault, .device(Microphone(id: "a", name: "A"))])
    }
}
