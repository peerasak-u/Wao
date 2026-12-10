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

    /// Wao names its models in the README, on the website and in the App Store description; a model added or re-pinned in
    /// code must be credited in all of them, with the revisions the app downloads.
    func testEveryModelIsCreditedEverywhereWaoNamesItsModels() throws {
        func text(_ path: String) throws -> String {
            try String(contentsOf: Paths.repo.appendingPathComponent(path), encoding: .utf8)
        }
        let metadata = try FileManager.default.subpathsOfDirectory(atPath: Paths.repo.appendingPathComponent("metadata/version").path)
            .filter { $0.hasSuffix(".json") }
        XCTAssertFalse(metadata.isEmpty)
        let surfaces = try ["README.md", "site/public/credits.html"].map { ($0, try text($0)) }
        for model in SpeechModel.allCases {
            let credit = model.credit
            // The App Store description drops OpenThai's "-Streaming".
            let names = [credit.title, credit.title.replacingOccurrences(of: "-Streaming", with: "")]
            for (path, body) in surfaces {
                XCTAssertTrue(body.contains(credit.title), "\(path) does not name \(credit.title)")
                for source in credit.sources {
                    XCTAssertTrue(body.contains(String(source.revision.prefix(7))),
                                  "\(path) does not name \(credit.title)'s revision \(source.revision.prefix(7))")
                }
            }
            for path in metadata {
                let body = try text("metadata/version/\(path)")
                XCTAssertTrue(names.contains(where: body.contains), "metadata/version/\(path) does not credit \(credit.title)")
            }
        }
    }

    /// A folder without revisions (Paxa's) pins each file by a SHA-256 the notice names instead.
    func testEveryDownloadIsPinnedToARevisionItsNoticeNames() {
        for model in SpeechModel.allCases {
            let sources = model.credit.sources
            let notice = model.credit.notice.text()
            for file in model.manifest.files {
                let url = file.url.absoluteString
                XCTAssertTrue(
                    sources.contains { url.contains("/\($0.repository)/") && url.contains("/\($0.revision)/") }
                        || file.sha256.map(notice.contains) == true,
                    "\(model): \(url) is not pinned to a revision its credit names, nor by a SHA-256 its notice names")
            }
        }
    }
}
