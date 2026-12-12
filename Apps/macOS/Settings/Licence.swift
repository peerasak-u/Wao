import Foundation
import WaoInference

/// A licence the About pane lists: a notice shared with the iPhone app, or a Swift package only the Mac app links.
enum Licence: Hashable, Identifiable {
    case shared(Notice)
    /// `name` is the package's name in project.yml; its text ships as Licences/<name>-LICENSE.txt.
    case package(name: String, licence: String)

    /// The emoji and CLDR data ship only with the iPhone keyboard.
    static let all: [Licence] = Notice.allCases.filter { $0 != .unicode }.map(Licence.shared) + [
        .package(name: "Sparkle", licence: "MIT"),
        .package(name: "KeyboardShortcuts", licence: "MIT"),
    ]

    var id: Self { self }

    var title: String {
        switch self {
        case .shared(let notice): notice.title
        case .package(let name, let licence): "\(name) · \(licence)"
        }
    }

    func text() -> String {
        switch self {
        case .shared(let notice):
            return notice.text()
        case .package(let name, _):
            guard let url = Bundle.main.url(forResource: "\(name)-LICENSE", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8)
            else { preconditionFailure("\(name)-LICENSE.txt missing from the app bundle; it lives in Apps/macOS/Licences") }
            return text
        }
    }
}
