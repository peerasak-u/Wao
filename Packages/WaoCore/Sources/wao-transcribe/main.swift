import Foundation
import WaoCore
import WaoInference

let usage = """
    wao-transcribe [--engine openthai|typhoon|openthai-edge|lomasub|poopey] [--model DIR] [--language th-TH|th-mix] [--decoding greedy|beam] [--hotwords FILE] [--no-cleanup] [--threads N]
        [--beam-width N] [--hotword-bonus X] [--beam-blank-bias X]
        [--deletion-guard SHARE | --no-deletion-guard] WAV...
    wao-transcribe --fetch-typhoon DIR | --fetch-openthai-edge DIR | --fetch-lomasub DIR | --fetch-poopey DIR

    Prints one JSON line per file: file, text, tokens, audio_seconds, seconds (features + encoder + decoder),
    encoder_seconds, decoder_seconds. --hotwords replaces the bundled vocabulary with FILE, one term per line
    (an empty file turns biasing off). The model defaults to $WAO_MODEL_DIR or .model-cache/int8, and for typhoon to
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

var engine = "openthai"
var model: String?
var threshold: Float?
var memory = false
var language = Language.thaiEnglishMix
var decoding = Decoding.beam
var words = Hotwords.bundled.words
var cleanup: TextCleanup?
var threads = 2
var beam = BeamSettings.poodPim
var files: [String] = []
var args = CommandLine.arguments.dropFirst()
while let arg = args.popFirst() {
    func value<T>(_ parse: (String) -> T?) -> T {
        guard let v = args.popFirst().flatMap(parse) else { fail("\(arg) needs a valid value") }
        return v
    }
    switch arg {
    case "--engine": engine = value { ["openthai", "typhoon", "openthai-edge", "lomasub", "poopey"].contains($0) ? $0 : nil }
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
    case "--beam-width": beam.width = value { Int($0) }
    case "--hotword-bonus": beam.hotwordBonus = value { Float($0) }
    case "--beam-blank-bias": beam.blankBias = value { Float($0) }
    case "--deletion-guard": beam.deletionGuard = value { Double($0) }
    case "--no-deletion-guard": beam.deletionGuard = nil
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
let transcriber: any SpeechRecognizer
if engine == "typhoon" {
    let lexicon = VocabularyBook(groups: [VocabularyGroup(name: "", words: words)]).lexicon
    transcriber = try TyphoonTranscriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_TYPHOON_DIR"] ?? ".model-cache/typhoon-asr-edge"),
        lexicon: cleanup.map { Lexicon(entries: lexicon.entries, cleanup: $0) } ?? lexicon, threshold: threshold)
} else if engine == "openthai-edge" {
    let lexicon = VocabularyBook(groups: [VocabularyGroup(name: "", words: words)]).lexicon
    transcriber = try TyphoonTranscriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_OPENTHAI_EDGE_DIR"] ?? ".model-cache/openthai2.1-asr-edge"),
        lexicon: cleanup.map { Lexicon(entries: lexicon.entries, cleanup: $0) } ?? lexicon, keywords: false)
} else if engine == "lomasub" {
    let lexicon = VocabularyBook(groups: [VocabularyGroup(name: "", words: words)]).lexicon
    transcriber = try WhisperTranscriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_LOMASUB_DIR"] ?? ".model-cache/lomasub-open"),
        lexicon: cleanup.map { Lexicon(entries: lexicon.entries, cleanup: $0) } ?? lexicon, threads: threads)
} else if engine == "poopey" {
    let lexicon = VocabularyBook(groups: [VocabularyGroup(name: "", words: words)]).lexicon
    transcriber = try PoopeyTranscriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_POOPEY_DIR"] ?? ".model-cache/paxa-poopeyasr-50m"),
        lexicon: cleanup.map { Lexicon(entries: lexicon.entries, cleanup: $0) } ?? lexicon, threads: threads)
} else {
    let hotwords = Hotwords(words: words)
    transcriber = try Transcriber(
        modelDirectory: URL(fileURLWithPath: model ?? environment["WAO_MODEL_DIR"] ?? ".model-cache/int8"), threads: threads,
        hotwords: hotwords, cleanup: cleanup ?? TextCleanup(hotwords: hotwords, corrections: .bundled), beam: beam)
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
