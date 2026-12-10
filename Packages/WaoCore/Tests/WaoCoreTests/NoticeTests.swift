import WaoInference
import XCTest

final class NoticeTests: XCTestCase {
    func testEveryNoticeShipsWithItsLicence() {
        XCTAssertTrue(Notice.openThaiASR.text().contains("OpenMDW License Agreement, version 1.1"))
        XCTAssertTrue(Notice.openThaiASR.text().contains("iApp Technology"))
        XCTAssertTrue(Notice.openThaiASR.text().contains("9f142a43e4d35a422c1c7dac40772ef707387ebc"))
        XCTAssertTrue(Notice.openThaiASR.text().contains("OpenThai2.1-ASR-Streaming-20261202/tree/v2.0"))
        XCTAssertTrue(Notice.onnxRuntime.text().contains("Copyright (c) Microsoft Corporation"))
        XCTAssertTrue(Notice.onnxRuntimeThirdParty.text().contains("THIRD PARTY SOFTWARE NOTICES"))
        XCTAssertTrue(Notice.openThaiEdge.text().contains("OpenThai Community License"))
        // The attribution its licence (5d) asks for, word for word.
        XCTAssertTrue(Notice.openThaiEdge.text().replacingOccurrences(of: "\n", with: " ")
            .contains("Built on OpenThai2.1 ASR Edge by iApp Technology, released under the OpenThai Community License 1.0."))
        XCTAssertTrue(Notice.openThaiEdge.text().contains("783ff111a86527de0997a4ab9293a4b5fec84096"))
        XCTAssertTrue(Notice.openThaiEdge.text().contains("NVIDIA NeMo Speech"))
        XCTAssertTrue(Notice.typhoonASR.text().contains("Attribution-ShareAlike 4.0 International"))
        XCTAssertTrue(Notice.typhoonASR.text().contains("typhoon-ai"))
        XCTAssertTrue(Notice.typhoonASR.text().contains("Typhoon ASR Edge by pongib"))
        // The credit Paxa Labs asks for, word for word, and both licences of the release.
        XCTAssertTrue(Notice.poopey.text().replacingOccurrences(of: "\n", with: " ").contains("Paxa PoopeyASR by Paxa Labs"))
        XCTAssertTrue(Notice.poopey.text().contains("Attribution-ShareAlike 4.0 International"))
        XCTAssertTrue(Notice.poopey.text().contains("Apache License"))
        XCTAssertTrue(Notice.typhoonEngine.text().contains("typhoon-asr 0.1.1, Apache-2.0"))
        XCTAssertTrue(Notice.typhoonEngine.text().contains("Apache License"))
        XCTAssertTrue(Notice.lomasubOpen.text().contains("Apache License"))
        XCTAssertTrue(Notice.lomasubOpen.text().contains("59c72dbddac3e4cb800b4503a88fc126d60b5a1a"))
        XCTAssertTrue(Notice.whisperCpp.text().contains("The ggml authors"))
        XCTAssertTrue(Notice.poodPim.text().contains("Copyright (c) 2026 Thirawat Sutalungka"))
        XCTAssertTrue(Notice.unicode.text().contains("UNICODE LICENSE V3"))
        XCTAssertTrue(Notice.unicode.text().contains("emoji-test.txt"))
        XCTAssertFalse(Notice.unicode.text().contains("PoodPim"))
    }

    func testLineEndingsAreUnix() {
        XCTAssertFalse(Notice.onnxRuntimeThirdParty.text().contains("\r"))
    }
}
