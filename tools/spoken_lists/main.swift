import Foundation

let encoder = JSONEncoder()
let training = CommandLine.arguments.contains("--features")
while let text = readLine() {
    if training, let proposal = SpokenList.propose(text) {
        print(String(decoding: try encoder.encode(proposal), as: UTF8.self))
    } else {
        let output = training ? text : SpokenList.format(text)
        print(String(decoding: try encoder.encode(SpokenList.Proposal(text: output, features: [])), as: UTF8.self))
    }
}
