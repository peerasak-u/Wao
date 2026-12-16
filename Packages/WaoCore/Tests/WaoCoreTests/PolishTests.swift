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
        XCTAssertEqual(PolishReply.judge(reply: "มาสายครับ", raw: raw), .fellBack(.rejected(.wordsDropped)))
    }

    // What Haiku answered under the first prompt: the list kept, the sentence before it gone.
    func testAListThatSwallowsItsIntroFallsBack() {
        let raw = "พรุ่งนี้ต้องทำสามอย่างนะข้อหนึ่งไปธนาคารข้อสองซื้อของเข้าบ้านข้อสามไปรับลูกที่โรงเรียนแล้วก็อย่าลืมโทรหาพี่ด้วยนะเพราะเขารออยู่"
        let reply = "1. ไปธนาคาร\n2. ซื้อของเข้าบ้าน\n3. ไปรับลูกที่โรงเรียน\n\nแล้วก็อย่าลืมโทรหาพี่ด้วยนะ เพราะเขารออยู่"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: raw), .fellBack(.rejected(.wordsDropped)))
    }

    func testAListThatDropsItsClosingFallsBack() {
        let raw = "วิธีทำไข่เจียวง่ายๆนะครับอย่างแรกตอกไข่ใส่ชามอย่างที่สองใส่น้ำปลาอย่างที่สามทอดจนเหลืองกรอบรับรองว่าอร่อยแน่นอนครับ"
        let reply = "วิธีทำไข่เจียวง่ายๆ นะครับ\n1. ตอกไข่ใส่ชาม\n2. ใส่น้ำปลา\n3. ทอดจนเหลืองกรอบ"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: raw), .fellBack(.rejected(.wordsDropped)))
    }

    // What Haiku answered once: words from nowhere in front of what was said.
    func testInventedWordsFallBack() {
        let raw = "พรุ่งนี้ประชุมสิบโมงนะครับเดี๋ยวผมส่งลิงก์ zoom ให้ใน line อีกทีครับ"
        let reply = "ทำความสะอาดและทำเครื่องหมายพรุ่งนี้ประชุมสิบโมงนะครับ เดี๋ยวผมส่งลิงก์ Zoom ให้ใน LINE อีกทีครับ"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: raw), .fellBack(.rejected(.wordsAdded)))
        XCTAssertEqual(PolishReply.judge(reply: "พรุ่งนี้ประชุมสิบโมงนะครับ เดี๋ยวผมส่งลิงก์ Zoom ให้ใน LINE อีกทีครับ", raw: raw),
                       .polished("พรุ่งนี้ประชุมสิบโมงนะครับ เดี๋ยวผมส่งลิงก์ Zoom ให้ใน LINE อีกทีครับ"))
    }

    func testMovedWordsFallBack() {
        let raw = "สวยมากเลยอ่ะชุดนี้ซื้อที่ไหนมาเนี่ย"
        XCTAssertEqual(PolishReply.judge(reply: "ชุดนี้สวยมากเลยอ่ะ ซื้อที่ไหนมาเนี่ย", raw: raw), .fellBack(.rejected(.wordsMoved)))
        XCTAssertEqual(PolishReply.judge(reply: "ประชุมพรุ่งนี้สิบโมงนะครับ", raw: "พรุ่งนี้ประชุมสิบโมงนะครับ"),
                       .fellBack(.rejected(.wordsMoved)))
        let story = "เมื่อวานฝนตกหนักเลยอยู่บ้านดูหนังทั้งวันไม่ได้ไปหรอก"
        XCTAssertEqual(PolishReply.judge(reply: "ไม่ได้ไปหรอก เมื่อวานฝนตกหนักเลยอยู่บ้านดูหนังทั้งวัน", raw: story),
                       .fellBack(.rejected(.wordsMoved)), "a sentence moved to the front")
        XCTAssertEqual(PolishReply.judge(reply: "สวยมากเลยอ่ะ ชุดนี้ซื้อที่ไหนมาเนี่ย", raw: raw), .polished("สวยมากเลยอ่ะ ชุดนี้ซื้อที่ไหนมาเนี่ย"),
                       "spaces are not moves")
    }

    func testParagraphsPass() {
        let raw = "เรียนคุณสมชายครับผมขอส่งใบเสนอราคามาให้ตามไฟล์แนบนะครับขอบคุณครับ"
        let reply = "เรียนคุณสมชายครับ\n\nผมขอส่งใบเสนอราคามาให้ตามไฟล์แนบนะครับ\n\nขอบคุณครับ"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: raw), .polished(reply))
    }

    func testAListBetweenItsIntroAndClosingPasses() {
        let raw = "พรุ่งนี้ต้องทำสามอย่างนะข้อหนึ่งไปธนาคารข้อสองซื้อของเข้าบ้านข้อสามไปรับลูกที่โรงเรียนแล้วก็อย่าลืมโทรหาพี่ด้วยนะเพราะเขารออยู่"
        let reply = "พรุ่งนี้ต้องทำสามอย่างนะ\n1. ไปธนาคาร\n2. ซื้อของเข้าบ้าน\n3. ไปรับลูกที่โรงเรียน\nแล้วก็อย่าลืมโทรหาพี่ด้วยนะ เพราะเขารออยู่"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: raw), .polished(reply))
    }

    func testAFixedWordOrATidiedFillerPasses() {
        XCTAssertEqual(PolishReply.judge(reply: "เดี๋ยวส่ง PR ให้ review ก่อนนะครับ", raw: "เดี๋ยวส่งพีอาร์ให้รีวิวก่อนนะครับ"),
                       .polished("เดี๋ยวส่ง PR ให้ review ก่อนนะครับ"))
        let raw = "คือแบบว่าเออผมว่าเราน่าจะต้องคุยกันเรื่องนี้ให้จบก่อนนะครับ"
        XCTAssertEqual(PolishReply.judge(reply: "คือแบบว่า ผมว่าเราน่าจะต้องคุยกันเรื่องนี้ให้จบก่อนนะครับ", raw: raw),
                       .polished("คือแบบว่า ผมว่าเราน่าจะต้องคุยกันเรื่องนี้ให้จบก่อนนะครับ"))
    }

    func testCountingWordsLeftInsideItemsPass() {
        let raw = "ข้อเสนอมีสองข้อข้อแรกเลื่อนการเปิดตัวข้อสองเพิ่มคนในทีม"
        let reply = "ข้อเสนอมีสองข้อ\n1. ข้อแรก เลื่อนการเปิดตัว\n2. ข้อสอง เพิ่มคนในทีม"
        XCTAssertEqual(PolishReply.judge(reply: reply, raw: raw), .polished(reply))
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

    func testAPresetReplacesOnlyTheRules() {
        let prompt = PolishPrompt(text: "ก", words: ["Wao"], instructions: "Fix only spelling.")
        XCTAssertEqual(prompt.system, "Fix only spelling.\n\nThe speaker's own words. Spell them exactly like this when you hear them: Wao")
        XCTAssertEqual(prompt.user, "<transcript>ก</transcript>")
        XCTAssertTrue(PolishPrompt(text: "ก", words: []).system == PolishPrompt.rules, "มาตรฐาน by default")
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

    func testClaudeSaysWhoIsLoggedIn() {
        let max = CLIResult(exitCode: 0, stdout: #"{"loggedIn": true, "authMethod": "claude.ai", "subscriptionType": "max", "email": "a@b.co"}"#)
        XCTAssertEqual(CLITool.claude.signIn(max).readiness, .loggedIn(plan: "Max"))
        XCTAssertEqual(CLITool.claude.signIn(max).email, "a@b.co")
        let team = CLIResult(exitCode: 0, stdout: #"{"loggedIn": true, "authMethod": "claude.ai", "subscriptionType": "Team"}"#)
        XCTAssertEqual(CLITool.claude.signIn(team).readiness, .loggedIn(plan: "Team"))
        let key = CLIResult(exitCode: 0, stdout: #"{"loggedIn": true, "authMethod": "api_key"}"#)
        XCTAssertEqual(CLITool.claude.signIn(key).readiness, .loggedIn(plan: "API key"))
        let unknownPlan = CLIResult(exitCode: 0, stdout: #"{"loggedIn": true, "authMethod": "claude.ai", "subscriptionType": "free"}"#)
        XCTAssertEqual(CLITool.claude.signIn(unknownPlan).readiness, .loggedIn(plan: nil))
        XCTAssertEqual(CLITool.claude.signIn(CLIResult(exitCode: 1, stdout: #"{"loggedIn": false}"#)).readiness, .loggedOut)
        XCTAssertEqual(CLITool.claude.signIn(CLIResult(exitCode: 0, stdout: "not json")).readiness, .loggedOut)
    }

    func testCodexSaysHowItIsLoggedIn() {
        XCTAssertEqual(CLITool.codex.signIn(CLIResult(exitCode: 0, stdout: "", stderr: "Logged in using ChatGPT\n")).readiness,
                       .loggedIn(plan: "ChatGPT"))
        XCTAssertEqual(CLITool.codex.signIn(CLIResult(exitCode: 0, stdout: "Logged in using an API key - sk-proj-***ABCD")).readiness,
                       .loggedIn(plan: "API key"))
        XCTAssertEqual(CLITool.codex.signIn(CLIResult(exitCode: 1, stdout: "", stderr: "Not logged in")).readiness, .loggedOut)
    }

    func testVersionsAreRead() {
        XCTAssertEqual(CLITool.claude.version(CLIResult(exitCode: 0, stdout: "2.1.341 (Claude Code)\n")), "2.1.341")
        XCTAssertEqual(CLITool.codex.version(CLIResult(exitCode: 0, stdout: "codex-cli 0.163.0\n")), "0.163.0")
        XCTAssertNil(CLITool.codex.version(CLIResult(exitCode: 1, stdout: "error")))
        XCTAssertNil(CLITool.agy.versionArguments, "agy --version is slow and updates agy")
    }

    func testTheListLineSaysWhatToFix() {
        XCTAssertEqual(ServiceStatus(readiness: .loggedIn(plan: "Max")).line(for: .claudeCode), "เข้าสู่ระบบแล้ว · Max")
        XCTAssertEqual(ServiceStatus(readiness: .loggedIn(plan: "ChatGPT")).line(for: .codex), "เข้าสู่ระบบแล้ว · ChatGPT · ช้า")
        XCTAssertEqual(ServiceStatus(readiness: .loggedOut).line(for: .codex), "ยังไม่ได้เข้าสู่ระบบ")
        XCTAssertEqual(ServiceStatus(readiness: .needsKey).line(for: .openRouter), "ยังไม่ใส่คีย์")
        XCTAssertEqual(ServiceStatus(readiness: .found).line(for: .antigravity), "พบในเครื่อง")
        XCTAssertTrue(ServiceStatus.Readiness.programMissing.isProblem)
        XCTAssertFalse(ServiceStatus.Readiness.found.isProblem)
    }

    func testProbing() async {
        let settings = PolishSettings()
        let missing = await ServiceStatus.probe(.antigravity, settings: settings, hasKey: false, with: FakeCLI(result: nil))
        XCTAssertEqual(missing, ServiceStatus(readiness: .notInstalled))
        var typed = settings
        typed.setProgram("/opt/claude", for: .claude)
        let badPath = await ServiceStatus.probe(.claudeCode, settings: typed, hasKey: false, with: FakeCLI(result: nil))
        XCTAssertEqual(badPath.readiness, .programMissing)

        let claude = FakeCLI(result: CLIResult(exitCode: 1, stdout: ""), byArguments: [
            ["auth", "status"]: CLIResult(exitCode: 0, stdout: #"{"loggedIn":true,"subscriptionType":"pro","email":"a@b.co"}"#),
            ["--version"]: CLIResult(exitCode: 0, stdout: "2.1.341 (Claude Code)"),
        ])
        let found = await ServiceStatus.probe(.claudeCode, settings: settings, hasKey: false, with: claude)
        XCTAssertEqual(found, ServiceStatus(readiness: .loggedIn(plan: "Pro"), version: "2.1.341",
                                            path: "/usr/local/bin/claude", email: "a@b.co"))
        let agy = await ServiceStatus.probe(.antigravity, settings: settings, hasKey: false, with: FakeCLI(result: CLIResult(exitCode: 0, stdout: "")))
        XCTAssertEqual(agy, ServiceStatus(readiness: .found, path: "/usr/local/bin/agy"))
        let api = await ServiceStatus.probe(.openAI, settings: settings, hasKey: true, with: FakeCLI(result: nil))
        XCTAssertEqual(api.readiness, .keySaved)
    }

    func testEveryServiceSuggestsItsDefaultFirst() {
        for provider in PolishProvider.allCases {
            XCTAssertFalse(provider.spec.models.isEmpty, provider.spec.title)
            XCTAssertEqual(Set(provider.spec.models.map(\.id)).count, provider.spec.models.count, provider.spec.title)
        }
        XCTAssertEqual(PolishProvider.claudeCode.spec.defaultModel, "haiku")
        XCTAssertEqual(PolishProvider.claudeCode.spec.speedNote, "ประมาณ 2 วินาทีต่อครั้ง")
        XCTAssertNil(PolishProvider.openAI.spec.speedNote)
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

    func testSettingsSavedBeforeProgramsStillLoad() throws {
        let old = #"{"provider":"codex","models":{"codex":"gpt-5"},"alwaysPolish":true}"#
        let settings = try JSONDecoder().decode(PolishSettings.self, from: Data(old.utf8))
        XCTAssertEqual(settings, PolishSettings(provider: .codex, models: [.codex: "gpt-5"], alwaysPolish: true))
        XCTAssertEqual(try JSONDecoder().decode(PolishSettings.self, from: Data("{}".utf8)), PolishSettings())
    }

    func testAProgramPathIsKeptTrimmedAndClearedWhenEmptied() throws {
        var settings = PolishSettings()
        settings.setProgram(" /opt/bin/codex ", for: .codex)
        XCTAssertEqual(settings.programs, [.codex: "/opt/bin/codex"])
        let saved = try JSONEncoder().encode(settings)
        XCTAssertTrue(String(decoding: saved, as: UTF8.self).contains(#""codex":"\/opt\/bin\/codex""#), "readable keys")
        settings.setProgram("", for: .codex)
        XCTAssertEqual(settings.programs, [:])
    }

    func testSettingsSavedBeforePresetsLoadWithTheStandardPrompt() throws {
        let old = #"{"provider":"claudeCode","models":{"claudeCode":"sonnet"},"alwaysPolish":true,"programs":{"codex":"/opt/codex"}}"#
        let settings = try JSONDecoder().decode(PolishSettings.self, from: Data(old.utf8))
        XCTAssertEqual(settings, PolishSettings(provider: .claudeCode, models: [.claudeCode: "sonnet"], alwaysPolish: true,
                                                programs: [.codex: "/opt/codex"]))
        XCTAssertEqual(settings.preset(for: .claudeCode), .standard)
    }

    func testEachModelPicksItsOwnPreset() throws {
        var settings = PolishSettings()
        let mine = PromptPreset(name: "ของฉัน", text: "Fix only spelling.")
        XCTAssertTrue(settings.savePreset(mine))
        settings.setPreset(mine.id, for: .claudeCode)
        XCTAssertEqual(settings.preset(for: .claudeCode), mine, "haiku, the default model")
        XCTAssertEqual(settings.preset(for: .codex), .standard)

        settings.setModel("sonnet", for: .claudeCode)
        XCTAssertEqual(settings.preset(for: .claudeCode), .standard, "a model not given one uses มาตรฐาน")
        settings.setModel("haiku", for: .claudeCode)
        XCTAssertEqual(settings.preset(for: .claudeCode), mine)

        let saved = try JSONDecoder().decode(PolishSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(saved.preset(for: .claudeCode), mine)

        settings.setPreset(PromptPreset.standard.id, for: .claudeCode)
        XCTAssertEqual(settings.prompts, [:], "มาตรฐาน is not stored")
    }

    func testADeletedPresetGoesBackToStandard() {
        var settings = PolishSettings()
        let mine = PromptPreset(name: "ของฉัน", text: "Fix only spelling.")
        settings.savePreset(mine)
        settings.setPreset(mine.id, for: .openRouter)
        settings.deletePreset(mine.id)
        XCTAssertEqual(settings.preset(for: .openRouter), .standard)
        XCTAssertEqual(settings.prompts, [:])
    }

    func testABlankPresetIsNeverUsed() {
        var settings = PolishSettings()
        XCTAssertFalse(settings.savePreset(PromptPreset(name: "ว่าง", text: " \n ")))
        XCTAssertFalse(settings.savePreset(PromptPreset(name: " ", text: "Fix only spelling.")))
        XCTAssertFalse(settings.savePreset(.standard), "มาตรฐาน is read-only")
        XCTAssertEqual(settings.presets, [])

        let blank = PromptPreset(name: "ว่าง", text: "")
        settings = PolishSettings(presets: [blank], prompts: [.codex: ["gpt-6-luna": blank.id]])
        XCTAssertEqual(settings.preset(for: .codex), .standard, "even one saved blank by hand")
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

/// A CLI that is missing (`result` nil) or answers after `delay`; `byArguments` answers particular calls.
actor FakeCLI: CLITransport {
    let result: CLIResult?
    let delay: Duration
    let byArguments: [[String]: CLIResult]
    private(set) var wasCancelled = false

    init(result: CLIResult?, delay: Duration = .zero, byArguments: [[String]: CLIResult] = [:]) {
        self.result = result
        self.delay = delay
        self.byArguments = byArguments
    }

    func run(_ call: CLIInvocation, tool: CLITool) async throws(PolishFailure) -> CLIResult {
        guard let result else { throw .notInstalled(binary: tool.binary) }
        do {
            try await Task.sleep(for: delay)
        } catch {
            wasCancelled = true
            return CLIResult(exitCode: 15, stdout: "")
        }
        let texts = call.arguments.compactMap { if case .text(let text) = $0 { text } else { nil } }
        return byArguments[texts] ?? result
    }

    func locate(_ tool: CLITool) async throws(PolishFailure) -> String {
        guard result != nil else { throw .notInstalled(binary: tool.binary) }
        return "/usr/local/bin/\(tool.binary)"
    }
}

final class CodexModelTests: XCTestCase {
    func testMenuAndEffortSurviveModelChangesAndRestart() throws {
        let models = CodexModel.catalog("""
        {"models":[
          {"slug":"a","visibility":"list","supported_reasoning_levels":[{"effort":"high"},{"effort":"low"}]},
          {"slug":"hidden","visibility":"hide"},
          {"slug":"b","visibility":"list","supported_reasoning_levels":[{"effort":"medium"}]},
          {"slug":"c","visibility":"list","supported_reasoning_levels":[]}
        ]}
        """)
        XCTAssertEqual(models.map(\.id), ["a", "b", "c"])
        var settings = try JSONDecoder().decode(PolishSettings.self, from: Data("{}".utf8))
        settings.setModel("a", for: .codex)
        XCTAssertEqual(settings.codexEffort(in: models), "low")
        settings.codexEfforts["a"] = "high"
        settings.setModel("b", for: .codex)
        XCTAssertEqual(settings.codexEffort(in: models), "medium")
        settings.setModel("c", for: .codex)
        XCTAssertNil(settings.codexEffort(in: models))
        settings = try JSONDecoder().decode(PolishSettings.self, from: JSONEncoder().encode(settings))
        settings.setModel("a", for: .codex)
        let call = CLITool.codex.invocation(model: "a", prompt: PolishPrompt(text: "ก", words: []),
                                            codexEffort: settings.codexEffort(in: models))
        XCTAssertTrue(call.arguments.contains(.text(#"model_reasoning_effort="high""#)))
        XCTAssertEqual(settings.codexEffort(in: CodexModel.catalog("invalid")), "high")
    }
}
