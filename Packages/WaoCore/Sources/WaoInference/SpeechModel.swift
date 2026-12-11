import Foundation
import WaoCore

/// The speech models the user can choose between. None ships in the app; each is downloaded once chosen.
public enum SpeechModel: String, CaseIterable, Codable, Sendable {
    case typhoonEdge = "typhoon-asr-edge"
    case poopey = "paxa-poopeyasr-50m"
    case openThaiEdge = "openthai2.1-asr-edge"
    case lomasubOpen = "lomasub-open"

    public static let standard = SpeechModel.typhoonEdge

    public static var models: URL {
        AppSupport.directory.appendingPathComponent("Models", isDirectory: true)
    }

    public var directory: URL { Self.models.appendingPathComponent(rawValue, isDirectory: true) }

    /// Models the app no longer offers. Phones that had one keep its files until `removeRetired` deletes them.
    static let retired = ["openthai2.0-asr-streaming-int8"]

    /// Safe to run at every launch: a directory already gone is left alone.
    public static func removeRetired(from models: URL = models) {
        for name in retired {
            try? FileManager.default.removeItem(at: models.appendingPathComponent(name, isDirectory: true))
        }
    }

    public var manifest: ModelManifest {
        switch self {
        case .typhoonEdge: .typhoonEdge()
        case .openThaiEdge: .openThaiEdge()
        case .lomasubOpen: .lomasubOpen()
        case .poopey: .poopey()
        }
    }
}

/// What a model list shows for each model, on the iPhone and the Mac alike.
extension SpeechModel {
    public var title: String { credit.title }
    public var maker: String { credit.maker }

    /// The download, rounded.
    public var size: String {
        switch self {
        case .typhoonEdge: "150 MB"
        case .poopey: "57 MB"
        case .openThaiEdge: "130 MB"
        case .lomasubOpen: "100 MB"
        }
    }

    public var summary: String {
        switch self {
        case .typhoonEdge: "เร็ว ฟังภาษาไทยได้ดี และเขียนคำอังกฤษจากคำที่คุณเพิ่มไว้ได้"
        case .poopey: "ใหม่ล่าสุด ดาวน์โหลดเล็กที่สุด และแม่นที่สุดในชุดทดสอบ TVSpeech ของเรา"
        case .openThaiEdge: "เล็กและเร็วเท่า Typhoon แม่นกว่าในเสียงประชุมและภาษาอีสาน"
        case .lomasubOpen: "Whisper small ที่ปรับมาให้ฟังภาษาไทยล้วน"
        }
    }

    /// Whether the recognizer writes in the user's own words. Every model cleans its text up with them; only Typhoon's
    /// engine has keyword verifiers, fitted to Typhoon's weights (TyphoonTranscriber).
    public var supportsVocabulary: Bool { self == .typhoonEdge }
}

/// Which model the user chose, kept across launches. Only the container app runs a model, so it lives in the app's
/// own defaults and not in the App Group.
public struct SpeechModelChoice {
    public static let key = "speechModel"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var chosen: SpeechModel? {
        get { defaults.string(forKey: Self.key).flatMap(SpeechModel.init) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: Self.key) }
    }

    /// Until the user chooses, the standard model, unless only another one has anything on the phone, so an update
    /// that changes the standard never strands someone with a model already downloaded. A retired choice is no choice.
    public func model(onPhone: (SpeechModel) -> Bool) -> SpeechModel {
        if let chosen { return chosen }
        if onPhone(.standard) { return .standard }
        return SpeechModel.allCases.first(where: onPhone) ?? .standard
    }
}

extension ModelManifest {
    /// typhoon-ai's own files, pinned to a revision, and the engine's description of the model: its configuration,
    /// tokenizer and keyword verifiers. `typhoonAI` and `engine` can point at a mirror or a test server.
    public static func typhoonEdge(
        typhoonAI: URL = URL(string: "https://huggingface.co/typhoon-ai/typhoon-asr-edge/resolve/da33d5b3ddb219e9151baf2b4429dfe50cfdc0f8/")!,
        engine: URL = URL(string: "https://raw.githubusercontent.com/pongib/typhoon-asr-inference/b22488108e9bd7123aa94327f377cf78fa41d2dc/models/typhoon-asr-edge/")!
    ) -> ModelManifest {
        func packed(_ name: String, at path: String) -> Packed {
            let source = RangeRecipe.typhoonEdge.sources[name]!
            return Packed(
                file: RemoteFile(name: name, url: typhoonAI.appendingPathComponent(path), size: source.size, sha256: source.sha256),
                outputs: Dictionary(uniqueKeysWithValues: source.outputs.map { ($0.path, $0.size) }),
                unpacking: .recipe(source.outputs))
        }
        func kept(_ name: String, _ size: UInt64, _ sha256: String) -> RemoteFile {
            RemoteFile(name: "edge/\(name)", url: engine.appendingPathComponent(name), size: size, sha256: sha256)
        }
        return ModelManifest(
            kept: [
                kept("config.json", 1330, "b4db5767e8d2b81215966e0676901c3c0c0ca3b3f27a33072b136ea36b627419"),
                kept("vocab.json", 29149, "c524fa728033dd2c1d88dbecda90706582eabbb28b4370a41381cd2705c7dfdc"),
                kept("tokenizer.json", 46585, "2468eed7cc48d209e2d1afb5c8a18a234321107766a6893d538672091e5f46ea"),
                kept("kws_verifier.json", 500036, "22b68627adc75ccf83ff733207ee148157691cd431fd9befbca1a81e939da9c8"),
                kept("kws_verifier_stage1.json", 498012, "da6fdacba778683f2686534b48d2394e6bb455def9b8dfb8ce7d629abfcc5d41"),
            ],
            packed: [
                packed("typhoon_asr_edge.nemo", at: "typhoon_asr_edge.nemo"),
                packed("translit_nn.pt", at: "keyword_boosting/translit_nn.pt"),
            ])
    }
}

extension ModelManifest {
    /// iApp's own .nemo, pinned to a revision. The network is Typhoon ASR Edge's, so the same engine runs it; the
    /// recipe also spells out its configuration and pieces. `iApp` can point at a mirror or a test server.
    public static func openThaiEdge(
        iApp: URL = URL(string: "https://huggingface.co/iapp/OpenThai2.1-ASR-Edge-20261205/resolve/783ff111a86527de0997a4ab9293a4b5fec84096/")!
    ) -> ModelManifest {
        let name = "OpenThai2.1-ASR-Edge-20261205.nemo"
        let source = RangeRecipe.openThaiEdge.sources[name]!
        return ModelManifest(
            kept: [],
            packed: [
                Packed(
                    file: RemoteFile(name: name, url: iApp.appendingPathComponent(name), size: source.size, sha256: source.sha256),
                    outputs: Dictionary(uniqueKeysWithValues: source.outputs.map { ($0.path, $0.size) }),
                    unpacking: .recipe(source.outputs)),
            ])
    }
}

extension ModelManifest {
    /// lomasub's own whisper.cpp file, pinned to a revision. `lomasub` can point at a mirror or a test server.
    public static func lomasubOpen(
        lomasub: URL = URL(string: "https://huggingface.co/lomasub/lomasub-open/resolve/59c72dbddac3e4cb800b4503a88fc126d60b5a1a/")!
    ) -> ModelManifest {
        ModelManifest(
            kept: [
                RemoteFile(
                    name: WhisperTranscriber.weights, url: lomasub.appendingPathComponent(WhisperTranscriber.weights),
                    size: 102_627_514, sha256: "cd9eaddff5ab9dee62267a62a92292f87efdfbcd89725bef24941931bd18661d"),
            ],
            packed: [])
    }
}

extension ModelManifest {
    /// Paxa's own copy of the release, the folder its JavaScript package loads from: Hugging Face gates the model
    /// behind a sign-in, and this folder never changes, since a new release of the weights gets a new one. The graph
    /// that reads the weights ships in the app (PoopeyTranscriber). `paxa` can point at a mirror or a test server.
    public static func poopey(
        paxa: URL = URL(string: "https://weights.paxalabs.com/paxa-poopeyasr-50m/")!
    ) -> ModelManifest {
        ModelManifest(
            kept: [
                RemoteFile(
                    name: "config.json", url: paxa.appendingPathComponent("config.json"),
                    size: 1109, sha256: "78358f5c3641330c906baa889367943c5d7d145d3c88a234f4112a7b24c4ca4b"),
                RemoteFile(
                    name: PoopeyTranscriber.weights, url: paxa.appendingPathComponent(PoopeyTranscriber.weights),
                    size: 56_904_080, sha256: "7eab7579fcf01491119c088eccef7d009095bb6ff877d77f99d11ffaafef001a"),
            ],
            packed: [])
    }
}

extension RangeRecipe {
    static let typhoonEdge = bundled("typhoon-edge-recipe")
    static let openThaiEdge = bundled("openthai-edge-recipe")

    private static func bundled(_ name: String) -> RangeRecipe {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url), let recipe = try? JSONDecoder().decode(RangeRecipe.self, from: data)
        else { preconditionFailure("\(name).json missing from the WaoInference bundle") }
        return recipe
    }
}
