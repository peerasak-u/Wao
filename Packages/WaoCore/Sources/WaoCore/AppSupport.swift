import Foundation

public enum AppSupport {
    /// Where the app keeps its models and vocabulary. The iPhone app owns its container's Application Support, and
    /// phones already have models there; the Mac app is not sandboxed and shares the folder with every other app.
    public static var directory: URL {
        #if os(macOS)
        URL.applicationSupportDirectory.appending(path: "Wao", directoryHint: .isDirectory)
        #else
        URL.applicationSupportDirectory
        #endif
    }
}

/// Only the app that runs the model reads the book, so it lives in the app's own folder, not the App Group.
public enum VocabularyStore {
    public static var url: URL { AppSupport.directory.appending(path: "vocabulary.json") }

    public static func load(from url: URL = url) -> VocabularyBook {
        guard let data = try? Data(contentsOf: url), let book = try? JSONDecoder().decode(VocabularyBook.self, from: data)
        else { return .bundled }
        return book
    }

    public static func save(_ book: VocabularyBook, to url: URL = url) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(book).write(to: url, options: .atomic)
    }
}
