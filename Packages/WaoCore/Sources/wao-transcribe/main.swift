import Foundation
import WaoCore
import WaoInference

let usage = """
    wao-transcribe [--engine typhoon|openthai-edge|lomasub|poopey] [--model DIR] [--language th-TH|th-mix] [--decoding greedy|beam]
        [--hotwords FILE] [--no-cleanup] [--threads N] [--threshold X] [--memory] WAV...
    wao-transcribe --fetch-typhoon DIR | --fetch-openthai-edge DIR | --fetch-lomasub DIR | --fetch-poopey DIR

    Prints one JSON line per file: file, text, tokens, audio_seconds, seconds (features + encoder + decoder),
    encoder_seconds, decoder_seconds. --hotwords replaces the bundled vocabulary with FILE, one term per line
    (an empty file turns biasing off). The engine defaults to typhoon. The model defaults, for typhoon, to
    $WAO_TYPHOON_DIR or .model-cache/typhoon-asr-edge, laid out as the app lays it out (edge/ and translit/), for
    openthai-edge to $WAO_OPENTHAI_EDGE_DIR or .model-cache/openthai2.1-asr-edge (edge/), for lomasub to
    $WAO_LOMASUB_DIR or .model-cache/lomasub-open, and for poopey to $WAO_POOPEY_DIR or .model-cache/paxa-poopeyasr-50m.
    --threshold X (typhoon) is the verifier probability a keyword needs; lines then also hold keywords.
    --fetch-typhoon, --fetch-openthai-edge, --fetch-lomasub and --fetch-poopey download the model there, the way the app does.
    --memory prints the process's memory footprint to stderr at the end.
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n\n\(usage)\n".utf8))
    exit(2)
}

func fetch(_ model: SpeechModel, into directory: URL) -> Never {
    let downloader = ModelDownloader(
        store: ModelStore(directory: directory, manifest: model.manifest), configuration: .default)
    downloader.observe { state in
        print(state)
        switch state {
        case .ready: exit(0)
        case .failed: exit(1)
        case .missing, .paused, .downloading: break
        }
    }
    downloader.start()
    dispatchMain()
}

var engine = "typhoon"
var model: String?
var threshold: Float?
var memory = false
var language = Language.thaiEnglishMix
var decoding = Decoding.beam
var words = Hotwords.bundled.words
var cleanup: TextCleanup?
var threads = 2
var files: [String] = []
var args = CommandLine.arguments.dropFirst()
while let arg = args.popFirst() {
    func value<T>(_ parse: (String) -> T?) -> T {
        guard let v = args.popFirst().flatMap(parse) else { fail("\(arg) needs a valid value") }
        return v
    }
    switch arg {
    case "--engine": engine = value { ["typhoon", "openthai-edge", "lomasub", "poopey"].contains($0) ? $0 : nil }
    case "--model": model = value { $0 }
    case "--threshold": threshold = value { Float($0) }
    case "--memory": memory = true
    case "--fetch-typhoon": fetch(.typhoonEdge, into: URL(fileURLWithPath: value { $0 }))
    case "--fetch-openthai-edge": fetch(.openThaiEdge, into: URL(fileURLWithPath: value { $0 }))
    case "--fetch-lomasub": fetch(.lomasubOpen, into: URL(fileURLWithPath: value { $0 }))
    case "--fetch-poopey": fetch(.poopey, into: URL(fileURLWithPath: value { $0 }))
    case "--language": language = value(Language.init(rawValue:))
    case "--decoding": decoding = value(Decoding.init(rawValue:))
    case "--hotwords": words = Hotwords(list: value { try? String(contentsOfFile: $0, encoding: .utf8) }).words
    case "--no-cleanup": cleanup = TextCleanup.none
    case "--threads": threads = value { Int($0) }
    case "-h", "--help":
        print(usage)
        exit(0)
    default:
        if arg.hasPrefix("--") { fail("unknown option \(arg)") }
        files.append(arg)
    }
}
if files.isEmpty { fail("no wav files") }

struct Line: Encodable {
    let file: String
    let text: String
    let tokens: [Int]
    let audio_seconds: Double
    let seconds: Double
    let encoder_seconds: Double
    let decoder_seconds: Double
    let keywords: [String]?
}

let environment = ProcessInfo.processInfo.environment
let entries = VocabularyBook(groups: [VocabularyGroup(name: "", words: words)]).lexicon.entries
let lexicon = Lexicon(entries: entries, cleanup: cleanup)
let transcriber: any SpeechRecognizer
if engine == "typhoon" {
    transcriber = try TyphoonTranscriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_TYPHOON_DIR"] ?? ".model-cache/typhoon-asr-edge"),
        lexicon: lexicon, threshold: threshold)
} else if engine == "openthai-edge" {
    transcriber = try TyphoonTranscriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_OPENTHAI_EDGE_DIR"] ?? ".model-cache/openthai2.1-asr-edge"),
        lexicon: lexicon, keywords: false)
} else if engine == "lomasub" {
    transcriber = try WhisperTranscriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_LOMASUB_DIR"] ?? ".model-cache/lomasub-open"),
        lexicon: lexicon, threads: threads)
} else {
    transcriber = try PoopeyTranscriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_POOPEY_DIR"] ?? ".model-cache/paxa-poopeyasr-50m"),
        lexicon: lexicon, threads: threads)
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
for file in files {
    let audio = try AudioFile.load16kMono(URL(fileURLWithPath: file))
    let r = try transcriber.transcribe(audio, language: language, decoding: decoding)
    let line = Line(file: file, text: r.text, tokens: r.tokens, audio_seconds: r.audioSeconds, seconds: r.totalSeconds,
                    encoder_seconds: r.encoderSeconds, decoder_seconds: r.decoderSeconds,
                    keywords: engine == "typhoon" ? r.keywords : nil)
    print(String(decoding: try encoder.encode(line), as: UTF8.self))
}
if memory {
    var info = rusage_info_v4()
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    let text = "footprint \(info.ri_phys_footprint / 1_000_000) MB, peak \(info.ri_lifetime_max_phys_footprint / 1_000_000) MB\n"
    FileHandle.standardError.write(Data(text.utf8))
}
