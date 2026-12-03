import WaoCore
import WaoInference
import XCTest

/// A model the user can choose is credited, and downloads exactly the revisions its notice names.
final class ModelCreditTests: XCTestCase {
    func testEveryModelHasItsOwnNotice() {
        let notices = SpeechModel.allCases.map(\.credit.notice)
        XCTAssertEqual(Set(notices).count, notices.count)
        for model in SpeechModel.allCases {
            let credit = model.credit
            let text = credit.notice.text()
            XCTAssertTrue(text.contains(credit.title), "\(model): notice does not name \(credit.title)")
            XCTAssertTrue(text.contains(credit.licence), "\(model): notice does not name \(credit.licence)")
            XCTAssertFalse(credit.sources.isEmpty, "\(model): no pinned source")
            for source in credit.sources {
                XCTAssertTrue(text.contains(source.revision), "\(model): notice does not name revision \(source.revision)")
            }
        }
    }

    func testEveryDownloadIsPinnedToARevisionItsNoticeNames() {
        for model in SpeechModel.allCases {
            let sources = model.credit.sources
            for file in model.manifest.files {
                let url = file.url.absoluteString
                XCTAssertTrue(
                    sources.contains { url.contains("/\($0.repository)/") && url.contains("/\($0.revision)/") },
                    "\(model): \(url) is not pinned to a revision its credit names")
            }
        }
    }
}
