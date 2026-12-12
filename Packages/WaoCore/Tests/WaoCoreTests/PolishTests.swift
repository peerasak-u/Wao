@testable import WaoCore
import XCTest

final class PolishReplyTests: XCTestCase {
    let list = "ข้อหนึ่งกินข้าวข้อสองกินยาข้อสามกินน้ำ"

    func testACorrectListPasses() {
        XCTAssertEqual(PolishReply.judge(reply: "1. กินข้าว\n2. กินยา\n3. กินน้ำ", raw: list), .polished("1. กินข้าว\n2. กินยา\n3. กินน้ำ"))
    }

    func testAListWithItsIntroPasses() {
        let raw = "สิ่งที่ต้องทำวันนี้มีสามอย่างอย่างแรกส่งงานอย่างที่สองโทรหาแม่อย่างที่สามจ่ายค่าไฟ"
        let reply = "สิ่งที่ต้องทำวันนี้มีสามอย่าง\n1. ส่งงาน\n2. โทรหาแม่\n3. จ่ายค่าไฟ"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: raw), .polished(reply))
    }

    func testThinkingAndAPreambleAreStripped() {
        let reply = "<think>The user lists three items.</think>\nHere is the cleaned text:\n1. กินข้าว\n2. กินยา\n3. กินน้ำ\n"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: list), .polished("1. กินข้าว\n2. กินยา\n3. กินน้ำ"))
    }

    func testAThaiPreambleAndEchoedTagsAreStripped() {
        let reply = "นี่คือข้อความที่เรียบเรียงแล้ว:\n<transcript>ประชุมพรุ่งนี้กี่โมงนะ</transcript>"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: "ประชุมพรุ่งนี้กี่โมงนะ"), .polished("ประชุมพรุ่งนี้กี่โมงนะ"))
    }

    func testACodeFenceIsStripped() {
        XCTAssertEqual(PolishReply.judge(reply: "```text\nกินข้าวนะ\n```", raw: "กินข้าวนะ"), .polished("กินข้าวนะ"))
    }

    func testATranslationFallsBack() {
        XCTAssertEqual(PolishReply.judge(reply: "1. Eat rice\n2. Take medicine\n3. Drink water", raw: list),
                       .fellBack(.rejected(.languageChanged)))
    }

    func testEnglishWordsInThaiAreNotATranslation() {
        let raw = "เดี๋ยวส่งพีอาร์ให้ review ก่อนนะครับ"
        XCTAssertEqual(PolishReply.judge(reply: "เดี๋ยวส่ง PR ให้ review ก่อนนะครับ", raw: raw), .polished("เดี๋ยวส่ง PR ให้ review ก่อนนะครับ"))
    }

    func testAnEmptyAnswerFallsBack() {
        XCTAssertEqual(PolishReply.judge(reply: "  \n<think>hm</think>", raw: list), .fellBack(.rejected(.empty)))
    }

    func testAnAnsweredRequestFallsBack() {
        let email = """
        เรียน หัวหน้าฝ่ายบุคคล ดิฉันขอแจ้งความประสงค์ลาออกจากตำแหน่งงาน โดยมีผลตั้งแต่วันที่ 31 ธันวาคม \
        ขอขอบคุณสำหรับโอกาสและประสบการณ์ที่ได้รับตลอดระยะเวลาที่ทำงาน ด้วยความเคารพ
        """
        XCTAssertEqual(PolishReply.judge(reply: email, raw: "ช่วยเขียนอีเมลลาออกให้หน่อย"), .fellBack(.rejected(.lengthChanged)))
    }

    func testAnAnswerFarShorterThanTheTextFallsBack() {
        let raw = "วันนี้ฝนตกหนักมากรถติดยาวตั้งแต่บ้านไปจนถึงที่ทำงานเลยมาสายนิดหน่อยนะครับ"
        XCTAssertEqual(PolishReply.judge(reply: "มาสายครับ", raw: raw), .fellBack(.rejected(.lengthChanged)))
    }

    func testAChattyOpeningFallsBack() {
        XCTAssertEqual(PolishReply.judge(reply: "Sure! กินข้าวกินยากินน้ำ", raw: "กินข้าวกินยากินน้ำ"), .fellBack(.rejected(.chatty)))
        XCTAssertEqual(PolishReply.judge(reply: "ได้ครับ ไปกินข้าวกัน", raw: "ได้ครับ ไปกินข้าวกัน"), .polished("ได้ครับ ไปกินข้าวกัน"),
                       "the speaker's own ได้ครับ stays")
    }

    func testEveryFallbackHasANoticeAndTheRawText() {
        let outcomes: [PolishOutcome] = [
            .fellBack(.notConfigured), .fellBack(.timedOut), .fellBack(.failed(.offline)), .fellBack(.rejected(.empty)),
        ]
        for outcome in outcomes {
            XCTAssertNotNil(outcome.notice, "\(outcome)")
            XCTAssertEqual(outcome.text(raw: "ก"), "ก")
        }
        XCTAssertNil(PolishOutcome.polished("ข").notice)
        XCTAssertEqual(PolishOutcome.polished("ข").text(raw: "ก"), "ข")
        XCTAssertNil(PolishOutcome.cancelled.notice, "Esc was the user's choice")
    }

    func testNoticeWording() {
        XCTAssertEqual(PolishNotice.needsSetup.text, "ยังไม่ได้ตั้งค่าการเรียบเรียง")
        XCTAssertEqual(PolishNotice.timedOut.text, "เรียบเรียงไม่ทัน วางข้อความเดิมแล้ว")
        XCTAssertEqual(PolishOutcome.fellBack(.failed(.notInstalled(binary: "codex"))).notice?.text,
                       "เรียบเรียงไม่สำเร็จ: ไม่พบ codex ในเครื่อง วางข้อความเดิมแล้ว")
        XCTAssertEqual(PolishOutcome.fellBack(.rejected(.chatty)).notice?.text,
                       "เรียบเรียงไม่สำเร็จ: ผลลัพธ์ไม่ตรงกับที่พูด วางข้อความเดิมแล้ว")
    }
}

final class PolishPromptTests: XCTestCase {
    func testTheTranscriptIsWrappedInTags() {
        XCTAssertEqual(PolishPrompt(text: "ก", words: []).user, "<transcript>ก</transcript>")
    }

    func testTheUsersWordsArePreferredSpellingsCapped() {
        let words = (0..<200).map { "word\($0)" }
        let prompt = PolishPrompt(text: "ก", words: words)
        XCTAssertTrue(prompt.system.contains("word0, word1"))
        XCTAssertTrue(prompt.system.contains("word79"))
        XCTAssertFalse(prompt.system.contains("word80"))
        XCTAssertFalse(PolishPrompt(text: "ก", words: []).system.contains("own words. Spell"))
    }

    func testCombinedPutsTheTextAfterTheInstructions() {
        let prompt = PolishPrompt(text: "ก", words: [])
        XCTAssertTrue(prompt.combined.hasPrefix(prompt.system))
        XCTAssertTrue(prompt.combined.hasSuffix("\n\nText:\n<transcript>ก</transcript>"))
    }
}

final class PolishProviderTests: XCTestCase {
    let prompt = PolishPrompt(text: "ก", words: [])

    func testClaudeCodeGetsTheTextOnStdinAndNoTools() {
        let call = CLITool.claude.invocation(model: "haiku", prompt: prompt)
        XCTAssertEqual(call.stdin, "<transcript>ก</transcript>")
        XCTAssertEqual(call.arguments, [
            "-p", "--model", "haiku", "--system-prompt", prompt.system, "--tools", "", "--no-session-persistence",
            "--setting-sources", "", "--strict-mcp-config", "--disable-slash-commands",
        ].map(CLIArg.text))
    }

    func testCodexWritesItsAnswerToAFile() {
        let call = CLITool.codex.invocation(model: "gpt-6-luna", prompt: prompt)
        XCTAssertEqual(call.stdin, "<transcript>ก</transcript>")
        XCTAssertEqual(Array(call.arguments.prefix(5)), ["exec", "-m", "gpt-6-luna", "-c", #"model_reasoning_effort="low""#].map(CLIArg.text))
        XCTAssertEqual(Array(call.arguments.suffix(9)), [
            .text("--skip-git-repo-check"), .text("--ephemeral"), .text("--ignore-user-config"), .text("--ignore-rules"),
            .text("-s"), .text("read-only"), .text("-o"), .outputFile, .text("-"),
        ])
        guard case .text(let instructions) = call.arguments[6] else { return XCTFail("developer_instructions") }
        XCTAssertTrue(instructions.hasPrefix(#"developer_instructions=""#))
        XCTAssertFalse(instructions.contains("\n"), "a TOML string, so codex reads the instructions whole")
        XCTAssertEqual(CLITool.codex.reply(CLIResult(exitCode: 0, stdout: "log", outputFile: "1. ก")), "1. ก")
    }

    func testAntigravityGetsEverythingAsOneArgument() {
        let call = CLITool.agy.invocation(model: "gemini-4-hydrogen-low", prompt: prompt)
        XCTAssertNil(call.stdin)
        XCTAssertEqual(call.arguments, [
            "-p", prompt.combined, "--model", "gemini-4-hydrogen-low", "--disable-slash-commands", "--print-timeout", "60s",
        ].map(CLIArg.text))
    }

    func testLoginStatusIsRead() {
        XCTAssertEqual(CLITool.claude.readiness(status: CLIResult(exitCode: 0, stdout: #"{"loggedIn": true, "authMethod": "claude.ai"}"#)),
                       .ready(binary: "claude"))
        XCTAssertEqual(CLITool.claude.readiness(status: CLIResult(exitCode: 1, stdout: #"{"loggedIn": false}"#)),
                       .loggedOut(binary: "claude"))
        XCTAssertEqual(CLITool.codex.readiness(status: CLIResult(exitCode: 0, stdout: "", stderr: "Logged in using ChatGPT")),
                       .ready(binary: "codex"))
        XCTAssertEqual(CLITool.codex.readiness(status: CLIResult(exitCode: 1, stdout: "", stderr: "Not logged in")),
                       .loggedOut(binary: "codex"))
        XCTAssertEqual(PolishReadiness.ready(binary: "claude").statusLine, "พบ claude ในเครื่อง ✓ เข้าสู่ระบบแล้ว")
        XCTAssertEqual(PolishReadiness.readyUnverified(binary: "agy").statusLine, "พบ agy ในเครื่อง")
        XCTAssertEqual(PolishReadiness.notInstalled(binary: "claude").statusLine, "ยังไม่ได้ติดตั้ง claude")
        XCTAssertEqual(PolishReadiness.loggedOut(binary: "claude").statusLine, "ยังไม่ได้เข้าสู่ระบบ claude")
    }

    func testProbing() async {
        let missing = FakeCLI(result: nil)
        let agy = await PolishReadiness.probe(.agy, with: missing)
        XCTAssertEqual(agy, .notInstalled(binary: "agy"))
        let claude = await PolishReadiness.probe(.claude, with: FakeCLI(result: CLIResult(exitCode: 0, stdout: #"{"loggedIn":true}"#)))
        XCTAssertEqual(claude, .ready(binary: "claude"))
        let found = await PolishReadiness.probe(.agy, with: FakeCLI(result: CLIResult(exitCode: 0, stdout: "")))
        XCTAssertEqual(found, .readyUnverified(binary: "agy"))
    }

    func testAFailedRunSaysWhy() {
        XCTAssertEqual(CLITool.claude.failure(CLIResult(exitCode: 1, stdout: "Invalid API key · Please run /login")),
                       .notLoggedIn(binary: "claude"))
        XCTAssertEqual(CLITool.codex.failure(CLIResult(exitCode: 1, stdout: "", stderr: "starting\nerror: model not found\n")),
                       .exited(code: 1, message: "error: model not found"))
        XCTAssertEqual(CLITool.agy.failure(CLIResult(exitCode: 2, stdout: "")).reason, "โปรแกรมหยุดกลางคัน (2)")
    }

    func testAPIRequestsTurnReasoningOff() throws {
        guard case .api(let openRouter) = PolishProvider.openRouter.spec.transport,
              case .api(let openAI) = PolishProvider.openAI.spec.transport else { return XCTFail("API providers") }
        let body = try XCTUnwrap(openRouter.request(model: "m", prompt: prompt, key: "k").httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual((json["reasoning"] as? [String: Bool])?["enabled"], false)
        XCTAssertEqual(json["temperature"] as? Double, 0)
        XCTAssertEqual((json["messages"] as? [[String: String]])?.last?["content"], "<transcript>ก</transcript>")
        let request = openAI.request(model: "m", prompt: prompt, key: "sk-1", options: .init(reasoningOff: true, temperature: false))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-1")
        let openAIJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        XCTAssertEqual(openAIJSON["reasoning_effort"] as? String, "minimal")
        XCTAssertNil(openAIJSON["temperature"])
    }

    func testSettingsKeepOnlyChangedModels() throws {
        var settings = PolishSettings()
        XCTAssertNil(settings.provider)
        XCTAssertEqual(settings.model(for: .claudeCode), "haiku")
        settings.setModel("sonnet", for: .claudeCode)
        settings.setModel(" ", for: .codex)
        settings.setModel("gpt-6-luna", for: .openAI)
        XCTAssertEqual(settings.models, [.claudeCode: "sonnet"])
        settings.provider = .claudeCode
        settings.alwaysPolish = true
        let saved = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(PolishSettings.self, from: saved), settings)
        XCTAssertTrue(String(decoding: saved, as: UTF8.self).contains(#""claudeCode":"sonnet""#), "readable keys")
    }
}

final class PolishEngineTests: XCTestCase {
    let prompt = PolishPrompt(text: "ข้อหนึ่งกินข้าวข้อสองกินยา", words: [])

    private func engine(_ provider: PolishProvider, key: String? = "k", chat: FakeChat = FakeChat([]),
                        cli: FakeCLI = FakeCLI(result: nil)) -> PolishEngine {
        PolishEngine(provider: provider, model: provider.spec.defaultModel, apiKey: key, chat: chat, cli: cli)
    }

    func testAGoodAnswerIsPolished() async {
        let outcome = await engine(.openAI, chat: FakeChat([(200, Self.completion("1. กินข้าว\n2. กินยา"))])).polish(prompt)
        XCTAssertEqual(outcome, .polished("1. กินข้าว\n2. กินยา"))
        let cli = await engine(.claudeCode, cli: FakeCLI(result: CLIResult(exitCode: 0, stdout: "1. กินข้าว\n2. กินยา\n"))).polish(prompt)
        XCTAssertEqual(cli, .polished("1. กินข้าว\n2. กินยา"))
    }

    func testAMissingKeyIsNotConfigured() async {
        let outcome = await engine(.openRouter, key: "").polish(prompt)
        XCTAssertEqual(outcome, .fellBack(.notConfigured))
    }

    func testUnauthorizedIsABadKey() async {
        let outcome = await engine(.openRouter, chat: FakeChat([(401, Data())])).polish(prompt)
        XCTAssertEqual(outcome, .fellBack(.failed(.badKey)))
    }

    func testAModelThatRejectsTheReasoningParameterIsAskedAgainWithoutIt() async {
        let chat = FakeChat([(400, Data(#"{"error":"Unsupported parameter: reasoning_effort"}"#.utf8)),
                             (400, Data(#"{"error":"temperature must be 1"}"#.utf8)),
                             (200, Self.completion("1. กินข้าว\n2. กินยา"))])
        let outcome = await engine(.openAI, chat: chat).polish(prompt)
        XCTAssertEqual(outcome, .polished("1. กินข้าว\n2. กินยา"))
        let bodies = await chat.bodies
        XCTAssertEqual(bodies.map { $0.keys.contains("reasoning_effort") }, [true, false, false])
        XCTAssertEqual(bodies.map { $0.keys.contains("temperature") }, [true, true, false])
    }

    func testOfflineFails() async {
        let outcome = await engine(.openAI, chat: FakeChat([])).polish(prompt)
        XCTAssertEqual(outcome, .fellBack(.failed(.offline)))
    }

    func testAJudgedAnswerCanFallBack() async {
        let outcome = await engine(.claudeCode, cli: FakeCLI(result: CLIResult(exitCode: 0, stdout: "1. Eat rice\n2. Take medicine"))).polish(prompt)
        XCTAssertEqual(outcome, .fellBack(.rejected(.languageChanged)))
    }

    func testAMissingCLIFails() async {
        let outcome = await engine(.codex).polish(prompt)
        XCTAssertEqual(outcome, .fellBack(.failed(.notInstalled(binary: "codex"))))
    }

    func testASlowBackendTimesOutAndIsStopped() async {
        let cli = FakeCLI(result: CLIResult(exitCode: 0, stdout: "1. กินข้าว"), delay: .seconds(60))
        var engine = engine(.claudeCode, cli: cli)
        XCTAssertEqual(engine.timeout, .seconds(20))
        engine.timeout = .milliseconds(100)
        let outcome = await engine.polish(prompt)
        XCTAssertEqual(outcome, .fellBack(.timedOut))
        let stopped = await cli.wasCancelled
        XCTAssertTrue(stopped, "the CLI is stopped, not left running")
    }

    func testEscCancels() async {
        let cli = FakeCLI(result: CLIResult(exitCode: 0, stdout: "1. กินข้าว"), delay: .seconds(60))
        let engine = engine(.claudeCode, cli: cli)
        let task = Task { await engine.polish(prompt) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        let outcome = await task.value
        XCTAssertEqual(outcome, .cancelled)
        let stopped = await cli.wasCancelled
        XCTAssertTrue(stopped)
    }

    static func completion(_ text: String) -> Data {
        try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["role": "assistant", "content": text]]]])
    }
}

/// Answers each request with the next status and body in line; with none left, the network is down.
actor FakeChat: ChatTransport {
    private var replies: [(Int, Data)]
    private(set) var bodies: [[String: Any]] = []

    init(_ replies: [(Int, Data)]) {
        self.replies = replies
    }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        bodies.append((try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]) ?? [:])
        guard !replies.isEmpty else { throw URLError(.notConnectedToInternet) }
        let (status, body) = replies.removeFirst()
        return (body, status)
    }
}

/// A CLI that is missing (`result` nil) or answers after `delay`.
actor FakeCLI: CLITransport {
    let result: CLIResult?
    let delay: Duration
    private(set) var wasCancelled = false

    init(result: CLIResult?, delay: Duration = .zero) {
        self.result = result
        self.delay = delay
    }

    func run(_ call: CLIInvocation, binary: String) async throws(PolishFailure) -> CLIResult {
        guard let result else { throw .notInstalled(binary: binary) }
        do {
            try await Task.sleep(for: delay)
        } catch {
            wasCancelled = true
            return CLIResult(exitCode: 15, stdout: "")
        }
        return result
    }

    func locate(_ binary: String) async throws(PolishFailure) -> String {
        guard result != nil else { throw .notInstalled(binary: binary) }
        return "/usr/local/bin/\(binary)"
    }
}
