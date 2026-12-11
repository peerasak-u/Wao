@testable import WaoCore
@testable import WaoInference
import XCTest

final class SpeechModelTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suite = "wao-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }

    private func standing(_ onPhone: Set<SpeechModel>) -> SpeechModel {
        SpeechModelChoice(defaults: UserDefaults(suiteName: suite)!).model { onPhone.contains($0) }
    }

    func testAFreshInstallStartsWithPoopey() {
        XCTAssertEqual(standing([]), .poopey)
        XCTAssertEqual(standing([.poopey]), .poopey)
    }

    func testAnUpdateKeepsTheModelAlreadyOnThePhone() {
        XCTAssertEqual(standing([.typhoonEdge]), .typhoonEdge)
        XCTAssertEqual(standing([.openThaiEdge]), .openThaiEdge)
        XCTAssertEqual(standing([.openThaiEdge, .poopey]), .poopey)
    }

    func testAChoicePersistsWhateverIsOnThePhone() {
        SpeechModelChoice(defaults: defaults).chosen = .openThaiEdge
        XCTAssertEqual(standing([.typhoonEdge]), .openThaiEdge)
        SpeechModelChoice(defaults: defaults).chosen = .typhoonEdge
        XCTAssertEqual(standing([.openThaiEdge]), .typhoonEdge)
        defaults.set("a-model-of-the-future", forKey: SpeechModelChoice.key)
        XCTAssertEqual(standing([.openThaiEdge]), .openThaiEdge, "an unknown choice is no choice")
    }

    /// OpenThai2.0-ASR-Streaming was a choice until it was retired.
    func testARetiredChoiceFallsBackToWhatIsOnThePhone() {
        defaults.set("openthai2.0-asr-streaming-int8", forKey: SpeechModelChoice.key)
        XCTAssertEqual(standing([]), .poopey)
        XCTAssertEqual(standing([.lomasubOpen]), .lomasubOpen)
    }

    func testARetiredModelsFilesAreDeletedAndDeletingAgainIsHarmless() throws {
        let models = root.appendingPathComponent("Models")
        let retired = models.appendingPathComponent("openthai2.0-asr-streaming-int8")
        let kept = models.appendingPathComponent(SpeechModel.typhoonEdge.rawValue)
        for directory in [retired, kept] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: directory.appendingPathComponent("weights"))
        }
        SpeechModel.removeRetired(from: models)
        XCTAssertFalse(FileManager.default.fileExists(atPath: retired.path))
        SpeechModel.removeRetired(from: models)
        XCTAssertFalse(FileManager.default.fileExists(atPath: retired.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.appendingPathComponent("weights").path), "a model still offered is kept")
    }

    /// An update in the middle of a first download finds its bytes nowhere in the store yet.
    func testADownloadUnderWayCountsAsOnThePhone() throws {
        let store = ModelStore(directory: root.appendingPathComponent("Models/t"), manifest: .lomasubOpen())
        XCTAssertFalse(store.hasDirectory)
        try store.prepare()
        XCTAssertTrue(store.hasDirectory)
        XCTAssertEqual(store.state(), .missing)
        try store.delete()
        XCTAssertFalse(store.hasDirectory)
    }

    func testTyphoonIsPinned() throws {
        let files = SpeechModel.typhoonEdge.manifest.files
        XCTAssertEqual(files.count, 7)
        XCTAssertTrue(files.allSatisfy { $0.sha256?.count == 64 && $0.url.scheme == "https" && !$0.url.path.contains("/main/") })
        let nemo = try XCTUnwrap(files.first { $0.name == "typhoon_asr_edge.nemo" })
        XCTAssertEqual(nemo.size, 133_335_040)
        XCTAssertEqual(nemo.sha256, "5a66e44bf6467c91ca01898cd166c7c57dc1482f5da66026fc87102fd78aa3b9")
        XCTAssertEqual(nemo.url.absoluteString, "https://huggingface.co/typhoon-ai/typhoon-asr-edge/resolve/da33d5b3ddb219e9151baf2b4429dfe50cfdc0f8/typhoon_asr_edge.nemo")
    }

    /// One download, iApp's own .nemo; everything else the engine reads is made from it by the bundled recipe.
    func testOpenThaiEdgeIsPinned() throws {
        let manifest = SpeechModel.openThaiEdge.manifest
        XCTAssertEqual(manifest.files.count, 1)
        let nemo = try XCTUnwrap(manifest.files.first)
        XCTAssertEqual(nemo.size, 133_150_720)
        XCTAssertEqual(nemo.sha256, "1d7ca4a77be756ae40b9ca7c81341ea366ab3dc6fbbbabf8cf6a166447480a93")
        XCTAssertEqual(nemo.url.absoluteString, "https://huggingface.co/iapp/OpenThai2.1-ASR-Edge-20261205/resolve/783ff111a86527de0997a4ab9293a4b5fec84096/OpenThai2.1-ASR-Edge-20261205.nemo")
        XCTAssertEqual(Set(manifest.packed[0].outputs.keys), ["edge/model.safetensors", "edge/config.json", "edge/vocab.json"])
    }

    /// Paxa's own folder, which a new release never changes, so each file is pinned by its SHA-256.
    func testPoopeyIsPinned() {
        let files = SpeechModel.poopey.manifest.files
        XCTAssertEqual(files.map(\.name), ["config.json", "model.int8.safetensors"])
        XCTAssertEqual(files.map(\.size), [1109, 56_904_080])
        XCTAssertEqual(files.map(\.sha256), [
            "78358f5c3641330c906baa889367943c5d7d145d3c88a234f4112a7b24c4ca4b",
            "7eab7579fcf01491119c088eccef7d009095bb6ff877d77f99d11ffaafef001a",
        ])
        XCTAssertEqual(files[1].url.absoluteString, "https://weights.paxalabs.com/paxa-poopeyasr-50m/model.int8.safetensors")
    }

    /// Poopey became the standard after Typhoon; a phone with only Typhoon on it keeps Typhoon.
    func testTyphoonIsUsedOnlyWhenChosenOrAlone() {
        XCTAssertEqual(standing([.poopey, .typhoonEdge]), .poopey)
        XCTAssertEqual(standing([.typhoonEdge]), .typhoonEdge)
        SpeechModelChoice(defaults: defaults).chosen = .typhoonEdge
        XCTAssertEqual(standing([.poopey]), .typhoonEdge)
    }

    func testLomasubIsPinned() throws {
        let files = SpeechModel.lomasubOpen.manifest.files
        XCTAssertEqual(files.count, 1)
        let weights = try XCTUnwrap(files.first)
        XCTAssertEqual(weights.name, "ggml-lomasub-open-q4_0.bin")
        XCTAssertEqual(weights.size, 102_627_514)
        XCTAssertEqual(weights.sha256, "cd9eaddff5ab9dee62267a62a92292f87efdfbcd89725bef24941931bd18661d")
        XCTAssertEqual(weights.url.absoluteString, "https://huggingface.co/lomasub/lomasub-open/resolve/59c72dbddac3e4cb800b4503a88fc126d60b5a1a/ggml-lomasub-open-q4_0.bin")
    }

    func testEveryModelHasItsOwnDirectory() {
        XCTAssertEqual(Set(SpeechModel.allCases.map(\.directory)).count, SpeechModel.allCases.count)
        XCTAssertEqual(SpeechModel.allCases, [.poopey, .typhoonEdge, .openThaiEdge, .lomasubOpen])
        XCTAssertEqual(SpeechModel.typhoonEdge.directory.path, AppSupport.directory.path + "/Models/typhoon-asr-edge")
    }

    /// Choosing lomasub-open is kept like any choice; it is never picked unasked except as the only model on the phone.
    func testLomasubIsUsedOnlyWhenChosenOrAlone() {
        XCTAssertEqual(standing([.lomasubOpen, .typhoonEdge]), .typhoonEdge)
        XCTAssertEqual(standing([.lomasubOpen, .openThaiEdge]), .openThaiEdge)
        XCTAssertEqual(standing([.lomasubOpen]), .lomasubOpen)
        SpeechModelChoice(defaults: defaults).chosen = .lomasubOpen
        XCTAssertEqual(standing([.typhoonEdge]), .lomasubOpen)
    }

    func testLomasubDownloadsIntoALoadableDirectory() async throws {
        let weights = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        let server = try RangeServer(files: ["ggml-lomasub-open-q4_0.bin": weights], expiresIn: 3600)
        defer { withExtendedLifetime(server) {} }
        let url = root.appendingPathComponent(UUID().uuidString)
        try weights.write(to: url)
        let pinned = SpeechModel.lomasubOpen.manifest.kept[0]
        let manifest = ModelManifest(kept: [RemoteFile(name: pinned.name, url: server.url(pinned.name), size: UInt64(weights.count), sha256: try url.sha256())], packed: [])
        let store = ModelStore(directory: root.appendingPathComponent("Models/lomasub"), manifest: manifest)
        let state = await run(ModelDownloader(store: store, configuration: .ephemeral))
        XCTAssertEqual(state, .ready(directory: store.directory))
        XCTAssertEqual(try Data(contentsOf: store.directory.appendingPathComponent(pinned.name)), weights)
        XCTAssertEqual(ModelManifest.lomasubOpen(lomasub: server.url("")).kept[0].url, server.url(pinned.name))
    }

    func testTheRecipeCopiesNoMoreThanItsSourceHolds() {
        for (name, source) in RangeRecipe.typhoonEdge.sources {
            for output in source.outputs {
                let copied = (output.ranges ?? []).reduce(0) { $0 + $1[1] }
                XCTAssertTrue((output.ranges ?? []).allSatisfy { $0[0] + $0[1] <= source.size }, name)
                XCTAssertEqual(output.size, output.text.map { UInt64($0.utf8.count) } ?? 8 + UInt64(output.header!.utf8.count) + copied, output.path)
            }
        }
    }

    // MARK: - Downloading

    func testAssemblesThePackedDownloadAndRemovesIt() async throws {
        let (server, store, made) = try serve()
        defer { withExtendedLifetime(server) {} }
        XCTAssertEqual(store.state(), .missing)
        let state = await run(ModelDownloader(store: store, configuration: .ephemeral))
        XCTAssertEqual(state, .ready(directory: store.directory))
        XCTAssertEqual(try Data(contentsOf: store.directory.appendingPathComponent("edge/model.bin")), made)
        XCTAssertEqual(try String(contentsOf: store.directory.appendingPathComponent("translit/vocab.json"), encoding: .utf8), "{}")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("w.nemo").path))
    }

    func testAWrongHashFailsAndTheRetryFetchesAgain() async throws {
        let (server, good, _) = try serve()
        defer { withExtendedLifetime(server) {} }
        let file = good.manifest.kept[0]
        let bad = ModelManifest(kept: [RemoteFile(name: file.name, url: file.url, size: file.size, sha256: String(repeating: "0", count: 64))],
                                packed: good.manifest.packed)
        let store = ModelStore(directory: good.directory, manifest: bad)
        let state = await run(ModelDownloader(store: store, configuration: .ephemeral))
        guard case .failed(let reason, _) = state else { return XCTFail("\(String(describing: state))") }
        XCTAssertTrue(reason.contains("SHA-256"), reason)
        XCTAssertEqual(store.keptBytes(file), 0, "the bad bytes are gone")
        XCTAssertFalse(store.isReady)
        let retried = await run(ModelDownloader(store: good, configuration: .ephemeral))
        XCTAssertEqual(retried, .ready(directory: good.directory))
    }

    func testAnAssemblyThatHashesWrongLeavesNothing() throws {
        let source = root.appendingPathComponent("s")
        try Data("0123456789".utf8).write(to: source)
        let output = try recipe(#"{"path":"o","size":10,"sha256":"00","header":"h","ranges":[[2,3]]}"#)
        let made = root.appendingPathComponent("o")
        XCTAssertThrowsError(try output.assemble(from: source, to: made))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["s"])
        let short = try recipe(#"{"path":"o","size":10,"sha256":"00","header":"h","ranges":[[8,3]]}"#)
        XCTAssertThrowsError(try short.assemble(from: source, to: made)) { XCTAssertTrue("\($0)".contains("ends before")) }
    }

    func testRemovingCancelsAndDeletes() async throws {
        let (server, store, _) = try serve(weights: 8 << 20)
        defer { withExtendedLifetime(server) {} }
        let downloader = ModelDownloader(store: store, configuration: .ephemeral)
        let states = AsyncStream<ModelState> { c in downloader.observe { c.yield($0) } }
        downloader.start()
        var removed = false
        for await state in states {
            if case .downloading(let p) = state, p.received > 2 << 20, !removed {
                removed = true
                downloader.remove()
            }
            if removed, state == .missing { break }
            if case .ready = state { return XCTFail("finished before it was cancelled") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory.path))
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(store.state(), .missing, "a late callback brought nothing back")

        let again = await run(downloader)
        XCTAssertEqual(again, .ready(directory: store.directory), "and it can be downloaded again")
        downloader.remove()
        for await state in AsyncStream<ModelState>(unfolding: { try? await Task.sleep(nanoseconds: 20_000_000); return store.state() }) where state == .missing { break }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory.path), "a finished model is deleted too")
    }

    func testOfflineFailsAndKeepsTheModelMissing() async throws {
        let gone = URL(string: "http://127.0.0.1:9/")!
        let store = ModelStore(directory: root.appendingPathComponent("Models/t"), manifest: .typhoonEdge(typhoonAI: gone, engine: gone))
        guard case .failed = await run(ModelDownloader(store: store, configuration: .ephemeral)) else { return XCTFail("unreachable should fail") }
        XCTAssertFalse(store.isReady)
    }

    /// The real official files through the real manifest, from a local server. Skips unless they are at WAO_TYPHOON_SOURCE.
    func testTheOfficialFilesBecomeALoadableModel() async throws {
        guard let path = ProcessInfo.processInfo.environment["WAO_TYPHOON_SOURCE"] else { throw XCTSkip("set WAO_TYPHOON_SOURCE") }
        let source = URL(fileURLWithPath: path)
        var files: [String: Data] = [:]
        for name in SpeechModel.typhoonEdge.manifest.files.map({ ($0.name as NSString).lastPathComponent }) {
            files[name] = try Data(contentsOf: source.appendingPathComponent(name))
        }
        let server = try RangeServer(files: files, expiresIn: 3600)
        let base = server.url("")
        let store = ModelStore(directory: root.appendingPathComponent("Models/typhoon"), manifest: .typhoonEdge(typhoonAI: base, engine: base))
        let state = await run(ModelDownloader(store: store, configuration: .ephemeral))
        XCTAssertEqual(state, .ready(directory: store.directory))
        _ = try SpeechModel.typhoonEdge.load(from: store.directory, lexicon: VocabularyBook.bundled.lexicon)
        withExtendedLifetime(server) {}
    }

    // MARK: - Helpers

    private func recipe(_ json: String) throws -> RangeRecipe.Output {
        try JSONDecoder().decode(RangeRecipe.Output.self, from: Data(json.utf8))
    }

    /// A model made like Typhoon's: one small file kept, and one large one assembled from ranges of a download.
    private func serve(weights: Int = 600_000) throws -> (RangeServer, ModelStore, Data) {
        let nemo = Data((0..<weights).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 251) })
        let made = withUnsafeBytes(of: UInt64(2).littleEndian) { Data($0) } + Data("{}".utf8) + nemo[500..<(weights - 1000)] + nemo[10..<30]
        let config = Data("config".utf8)
        let server = try RangeServer(files: ["w.nemo": nemo, "config.json": config], expiresIn: 3600)
        func sha(_ data: Data) throws -> String {
            let url = root.appendingPathComponent(UUID().uuidString)
            try data.write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            return try url.sha256()
        }
        let outputs = try [
            recipe(#"{"path":"edge/model.bin","size":\#(made.count),"sha256":"\#(sha(made))","header":"{}","ranges":[[500,\#(weights - 1500)],[10,20]]}"#),
            recipe(#"{"path":"translit/vocab.json","size":2,"sha256":"\#(sha(Data("{}".utf8)))","text":"{}"}"#),
        ]
        let manifest = try ModelManifest(
            kept: [RemoteFile(name: "edge/config.json", url: server.url("config.json"), size: UInt64(config.count), sha256: sha(config))],
            packed: [.init(file: RemoteFile(name: "w.nemo", url: server.url("w.nemo"), size: UInt64(weights), sha256: sha(nemo)),
                           outputs: Dictionary(uniqueKeysWithValues: outputs.map { ($0.path, $0.size) }), unpacking: .recipe(outputs))])
        return (server, ModelStore(directory: root.appendingPathComponent("Models/t"), manifest: manifest), made)
    }

    private func run(_ downloader: ModelDownloader) async -> ModelState? {
        let states = AsyncStream<ModelState> { c in downloader.observe { c.yield($0) } }
        downloader.start()
        var started = false
        for await state in states {
            switch state {
            case .downloading: started = true
            case .ready: return state
            case .failed where started: return state
            default: break
            }
        }
        return nil
    }

    func testEveryModelHasAOneLineSummaryAndOnlyTyphoonTakesTheVocabulary() {
        for model in SpeechModel.allCases {
            XCTAssertFalse(model.summary.isEmpty, "\(model)")
            XCTAssertFalse(model.summary.contains("\n"), "\(model)")
            XCTAssertTrue(model.size.hasSuffix(" MB"), "\(model)")
        }
        XCTAssertEqual(SpeechModel.allCases.filter(\.supportsVocabulary), [.typhoonEdge])
    }
}
