import Foundation

/// The services เรียบเรียง can send text to. Every fact about each lives in this file; nothing else switches on it.
public enum PolishProvider: String, CaseIterable, Codable, CodingKeyRepresentable, Identifiable, Sendable {
    case openRouter, openAI, claudeCode, codex, antigravity

    public var id: Self { self }

    public var spec: ProviderSpec {
        switch self {
        case .openRouter:
            ProviderSpec(title: "OpenRouter", models: [
                SuggestedModel(id: "google/gemini-3.5-flash-lite", title: "Gemini 3.5 Flash Lite", note: "แนะนำ เร็ว"),
                SuggestedModel(id: "google/gemini-2.5-flash-lite", title: "Gemini 2.5 Flash Lite", note: "ถูกที่สุด"),
            ], timeout: .seconds(7), typicalSeconds: nil,
            transport: .api(APISpec(endpoint: URL(string: "https://openrouter.ai/api/v1/chat/completions")!,
                                    keyPage: URL(string: "https://openrouter.ai/keys")!,
                                    reasoningOff: ["reasoning": .object(["enabled": .bool(false)])])))
        case .openAI:
            ProviderSpec(title: "OpenAI", models: [
                SuggestedModel(id: "gpt-6-luna", title: "GPT-6 Luna", note: "แนะนำ"),
            ], timeout: .seconds(7), typicalSeconds: nil,
            transport: .api(APISpec(endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!,
                                    keyPage: URL(string: "https://platform.openai.com/api-keys")!,
                                    reasoningOff: ["reasoning_effort": .string("minimal")])))
        case .claudeCode:
            ProviderSpec(title: "Claude Code", models: [
                SuggestedModel(id: "haiku", title: "Haiku", note: "แนะนำ เร็วสุด"),
                SuggestedModel(id: "sonnet", title: "Sonnet", note: "แม่นกว่า ช้ากว่า"),
            ], timeout: .seconds(20), typicalSeconds: 2, transport: .cli(.claude))
        case .codex:
            ProviderSpec(title: "Codex", models: [
                SuggestedModel(id: "gpt-6-luna", title: "GPT-6 Luna", note: "แนะนำ"),
            ], timeout: .seconds(20), typicalSeconds: 15, transport: .cli(.codex))
        case .antigravity:
            ProviderSpec(title: "Antigravity", models: [
                SuggestedModel(id: "gemini-4-hydrogen-low", title: "Gemini 4 Hydrogen", note: "แนะนำ"),
                SuggestedModel(id: "gemini-4-neon-low", title: "Gemini 4 Neon", note: nil),
            ], timeout: .seconds(20), typicalSeconds: 6, transport: .cli(.agy))
        }
    }
}

public struct ProviderSpec: Sendable {
    public enum Transport: Sendable {
        case api(APISpec)
        case cli(CLITool)
    }

    public let title: String
    /// The models the pane offers, best first; the first is the default.
    public let models: [SuggestedModel]
    /// After this the raw text is pasted with "เรียบเรียงไม่ทัน". Not a setting (owner decision).
    public let timeout: Duration
    /// Measured on the maintainer's Mac; nil where nobody has measured it.
    public let typicalSeconds: Int?
    public let transport: Transport

    public var defaultModel: String { models[0].id }

    public var speedNote: String? { typicalSeconds.map { "ประมาณ \($0) วินาทีต่อครั้ง" } }

    /// Slow enough that the list says so.
    public var isSlow: Bool { (typicalSeconds ?? 0) >= 10 }
}

public struct SuggestedModel: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let note: String?
}

/// An OpenAI-compatible chat-completions endpoint.
public struct APISpec: Sendable {
    public let endpoint: URL
    public let keyPage: URL
    /// The body fields that turn reasoning off or down; each service names them differently.
    let reasoningOff: [String: JSONValue]

    /// What a request may carry. A model the user typed can reject either, so each can be dropped on a retry.
    struct Options: Equatable {
        var reasoningOff = true
        var temperature = true
    }

    func request(model: String, prompt: PolishPrompt, key: String, options: Options = Options()) -> URLRequest {
        var body: [String: JSONValue] = [
            "model": .string(model),
            "messages": .array([
                .object(["role": .string("system"), "content": .string(prompt.system)]),
                .object(["role": .string("user"), "content": .string(prompt.user)]),
            ]),
        ]
        if options.temperature { body["temperature"] = .number(0) }
        if options.reasoningOff { body.merge(reasoningOff) { $1 } }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(JSONValue.object(body))
        return request
    }

    enum Reply: Equatable {
        case text(String)
        case failed(PolishFailure)
        /// HTTP 400 that names a parameter we can leave out.
        case retry(Options)
    }

    static func reply(status: Int, body: Data, sent options: Options) -> Reply {
        switch status {
        case 200..<300:
            struct Response: Decodable {
                struct Choice: Decodable {
                    struct Message: Decodable { let content: String? }
                    let message: Message
                }
                let choices: [Choice]
            }
            let content = (try? JSONDecoder().decode(Response.self, from: body))?.choices.first?.message.content
            return .text(content ?? "")
        case 400:
            let message = String(decoding: body, as: UTF8.self).lowercased()
            if options.reasoningOff, message.contains("reasoning") {
                return .retry(Options(reasoningOff: false, temperature: options.temperature))
            }
            if options.temperature, message.contains("temperature") {
                return .retry(Options(reasoningOff: options.reasoningOff, temperature: false))
            }
            return .failed(.http(status))
        case 401, 403: return .failed(.badKey)
        case 402, 429: return .failed(.quota)
        default: return .failed(.http(status))
        }
    }
}

/// The CLIs of subscriptions the user already has, run as the user from their own login.
public enum CLITool: String, Codable, CodingKeyRepresentable, Sendable {
    case claude, codex, agy

    public var binary: String { rawValue }

    /// Each CLI answers once and does nothing else: no tools, no session kept, none of the user's own config.
    public func invocation(model: String, prompt: PolishPrompt, codexEffort: String? = "low") -> CLIInvocation {
        switch self {
        case .claude:
            CLIInvocation(arguments: [
                "-p", "--model", model, "--system-prompt", prompt.system, "--tools", "", "--no-session-persistence",
                "--setting-sources", "", "--strict-mcp-config", "--disable-slash-commands",
            ].map(CLIArg.text), stdin: prompt.user)
        case .codex:
            CLIInvocation(arguments: [.text("exec"), .text("-m"), .text(model)] + (codexEffort.map {
                [CLIArg.text("-c"), .text("model_reasoning_effort=\(Self.tomlString($0))")]
            } ?? []) + [
                .text("-c"), .text("developer_instructions=\(Self.tomlString(prompt.system))"),
                .text("--skip-git-repo-check"), .text("--ephemeral"), .text("--ignore-user-config"), .text("--ignore-rules"),
                .text("-s"), .text("read-only"), .text("-o"), .outputFile, .text("-"),
            ], stdin: prompt.user)
        case .agy:
            // agy has no system prompt and ignores stdin.
            CLIInvocation(arguments: [
                "-p", prompt.combined, "--model", model, "--disable-slash-commands", "--print-timeout", "60s",
            ].map(CLIArg.text), stdin: nil)
        }
    }

    public func reply(_ result: CLIResult) -> String {
        switch self {
        case .claude, .agy: result.stdout
        case .codex: result.outputFile ?? result.stdout
        }
    }

    /// The arguments that ask whether the user is logged in; nil when the CLI has no way to ask.
    public var statusArguments: [String]? {
        switch self {
        case .claude: ["auth", "status"]
        case .codex: ["login", "status"]
        case .agy: nil
        }
    }

    /// nil for agy: `agy --version` takes seconds and updates agy as it goes.
    public var versionArguments: [String]? {
        switch self {
        case .claude, .codex: ["--version"]
        case .agy: nil
        }
    }

    /// `claude --version` prints "2.1.341 (Claude Code)"; `codex --version` prints "codex-cli 0.163.0".
    public func version(_ result: CLIResult) -> String? {
        guard result.exitCode == 0 else { return nil }
        let words = result.stdout.split(whereSeparator: \.isWhitespace)
        let word = switch self {
        case .claude: words.first
        case .codex, .agy: words.last
        }
        return word.map(String.init)
    }

    /// Reads the status command's output: `claude auth status` prints JSON; `codex login status` exits 0 and says
    /// "Logged in using ChatGPT" or "Logged in using an API key" (on stderr).
    public func signIn(_ result: CLIResult) -> (readiness: ServiceStatus.Readiness, email: String?) {
        switch self {
        case .claude:
            struct Status: Decodable {
                let loggedIn: Bool
                let authMethod: String?
                let subscriptionType: String?
                let email: String?
            }
            guard let status = try? JSONDecoder().decode(Status.self, from: Data(result.stdout.utf8)), status.loggedIn
            else { return (.loggedOut, nil) }
            let plans = ["max": "Max", "pro": "Pro", "team": "Team", "enterprise": "Enterprise"]
            let method = status.authMethod?.lowercased() ?? ""
            let plan = method.contains("key") || method.contains("api") ? "API key"
                : status.subscriptionType.flatMap { plans[$0.lowercased()] }
            return (.loggedIn(plan: plan), status.email)
        case .codex:
            let output = result.stdout + result.stderr
            guard result.exitCode == 0, output.contains("Logged in") else { return (.loggedOut, nil) }
            let plan = output.contains("API key") ? "API key" : output.contains("ChatGPT") ? "ChatGPT" : nil
            return (.loggedIn(plan: plan), nil)
        case .agy:
            return (.found, nil)
        }
    }

    /// Why a run that exited with an error failed, in words the user can act on.
    public func failure(_ result: CLIResult) -> PolishFailure {
        let output = result.stderr + "\n" + result.stdout
        let lowered = output.lowercased()
        if ["not logged in", "/login", "please log in", "login required", "unauthorized"].contains(where: lowered.contains) {
            return .notLoggedIn(binary: binary)
        }
        let last = output.split(whereSeparator: \.isNewline).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return .exited(code: result.exitCode, message: String(last.prefix(80)))
    }

    private static func tomlString(_ text: String) -> String {
        var escaped = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            case "\n": escaped += "\\n"
            case "\r": escaped += "\\r"
            case "\t": escaped += "\\t"
            default: escaped.unicodeScalars.append(scalar)
            }
        }
        return "\"\(escaped)\""
    }
}

public enum CLIArg: Equatable, Sendable {
    case text(String)
    /// A temporary file the CLI writes its answer to; the runner makes it, reads it and removes it.
    case outputFile
}

/// What to spawn, as data, so tests check the argv without running anything.
public struct CLIInvocation: Equatable, Sendable {
    public var arguments: [CLIArg]
    /// Written then closed; nil means /dev/null.
    public var stdin: String?

    public init(arguments: [CLIArg], stdin: String?) {
        self.arguments = arguments
        self.stdin = stdin
    }
}

public struct CLIResult: Equatable, Sendable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
    /// The output file's contents, when the invocation asked for one.
    public var outputFile: String?

    public init(exitCode: Int32, stdout: String, stderr: String = "", outputFile: String? = nil) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.outputFile = outputFile
    }
}

/// What the pane knows about one service: whether it can run, and what the CLI said about itself.
public struct ServiceStatus: Equatable, Sendable {
    public enum Readiness: Equatable, Sendable {
        case keySaved
        case needsKey
        /// `plan` is how the user signed in, such as "Max" or "ChatGPT", when the CLI says.
        case loggedIn(plan: String?)
        case loggedOut
        /// Found, but the CLI has no way to ask whether the user is logged in.
        case found
        case notInstalled
        /// The program the user typed is not an executable file.
        case programMissing

        /// Something the user has to fix before เรียบเรียง works.
        public var isProblem: Bool {
            switch self {
            case .needsKey, .loggedOut, .notInstalled, .programMissing: true
            case .keySaved, .loggedIn, .found: false
            }
        }

        public var summary: String {
            switch self {
            case .keySaved: "ใส่คีย์แล้ว"
            case .needsKey: "ยังไม่ใส่คีย์"
            case .loggedIn(let plan?): "เข้าสู่ระบบแล้ว · \(plan)"
            case .loggedIn(nil): "เข้าสู่ระบบแล้ว"
            case .loggedOut: "ยังไม่ได้เข้าสู่ระบบ"
            case .found: "พบในเครื่อง"
            case .notInstalled: "ยังไม่ได้ติดตั้ง"
            case .programMissing: "ไม่พบโปรแกรมตามที่ใส่ไว้"
            }
        }

        /// What to do about a problem, under the summary.
        public var remedy: String? {
            switch self {
            case .needsKey: "วางคีย์ API ด้านล่าง"
            case .loggedOut: "เข้าสู่ระบบใน Terminal ก่อน แล้วกดเช็กอีกครั้ง"
            case .notInstalled: "ติดตั้งแล้วกดเช็กอีกครั้ง หรือใส่ที่อยู่โปรแกรมด้านล่าง"
            case .programMissing: "แก้ที่อยู่ด้านล่าง หรือลบออกให้เว่าหาเอง"
            case .keySaved, .loggedIn, .found: nil
            }
        }
    }

    public var readiness: Readiness
    public var version: String?
    /// Where the CLI is; with no program typed, the one found in the user's PATH.
    public var path: String?
    public var email: String?

    public init(readiness: Readiness, version: String? = nil, path: String? = nil, email: String? = nil) {
        self.readiness = readiness
        self.version = version
        self.path = path
        self.email = email
    }

    /// The line under the service's name in the list.
    public func line(for provider: PolishProvider) -> String {
        provider.spec.isSlow && !readiness.isProblem ? readiness.summary + " · ช้า" : readiness.summary
    }

    /// Asks the CLI whether it is there, who is logged in and its version, the last two at once.
    public static func probe(_ provider: PolishProvider, settings: PolishSettings, hasKey: Bool,
                             with cli: any CLITransport) async -> ServiceStatus {
        guard case .cli(let tool) = provider.spec.transport else {
            return ServiceStatus(readiness: hasKey ? .keySaved : .needsKey)
        }
        let path: String
        do {
            path = try await cli.locate(tool)
        } catch {
            return ServiceStatus(readiness: settings.programs[tool] == nil ? .notInstalled : .programMissing)
        }
        async let version = ask(tool, tool.versionArguments, with: cli).map(tool.version) ?? nil
        async let signIn = ask(tool, tool.statusArguments, with: cli).map(tool.signIn) ?? (.found, nil)
        let (readiness, email) = await signIn
        return ServiceStatus(readiness: readiness, version: await version, path: path, email: email)
    }

    private static func ask(_ tool: CLITool, _ arguments: [String]?, with cli: any CLITransport) async -> CLIResult? {
        guard let arguments else { return nil }
        return try? await cli.run(CLIInvocation(arguments: arguments.map(CLIArg.text), stdin: nil), tool: tool)
    }
}

/// A JSON value, for request bodies whose fields differ per service.
enum JSONValue: Encodable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
