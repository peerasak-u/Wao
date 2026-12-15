import Foundation

extension Bundle {
    static let module = Bundle(path: CommandLine.arguments[1])!
}
guard let model = SpokenListModel.bundled() else { fatalError("No readable weights") }
let cutoffs = CommandLine.arguments.dropFirst(2).compactMap(Float.init)
precondition(cutoffs.count == 3)
let encoder = JSONEncoder()
while let line = readLine() {
    let text = try JSONDecoder().decode(String.self, from: Data(line.utf8))
    let result = SpokenList.candidate(text, model: model, cutoffs: cutoffs)
    print(String(decoding: try encoder.encode(result), as: UTF8.self))
}
