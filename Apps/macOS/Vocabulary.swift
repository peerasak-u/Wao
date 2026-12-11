import Foundation
import Observation
import WaoCore

/// The user's own words. Every change is saved and reaches the loaded model at once.
@MainActor @Observable
final class Vocabulary {
    var book: VocabularyBook {
        didSet {
            guard book != oldValue else { return }
            do {
                try VocabularyStore.save(book)
                error = nil
            } catch {
                self.error = "บันทึกคำไม่สำเร็จ: \(error.localizedDescription)"
            }
            let lexicon = book.lexicon
            Task { await transcriber.use(lexicon) }
        }
    }
    private(set) var error: String?

    @ObservationIgnored private let transcriber: Transcriber

    init(book: VocabularyBook, transcriber: Transcriber) {
        self.book = book
        self.transcriber = transcriber
    }
}
