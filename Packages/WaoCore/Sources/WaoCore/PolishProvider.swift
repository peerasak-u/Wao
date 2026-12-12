import Foundation

/// The services เรียบเรียง can send text to. Every fact about each lives in this file; nothing else switches on it.
public enum PolishProvider: String, CaseIterable, Codable, CodingKeyRepresentable, Identifiable, Sendable {
    case openRouter, openAI, claudeCode, codex, antigravity

    public var id: Self { self }

    public var spec: ProviderSpec {
        switch self {
        case .openRouter:
            ProviderSpec(title: "OpenRouter", defaultModel: "google/gemini-3.5-flash-lite", timeout: .seconds(7), speedNote: nil,
                         transport: .api(APISpec(endpoint: URL(string: "https://openrouter.ai/api/v1/chat/completions")!,
                                                 keyPage: URL(string: "https://openrouter.ai/keys")!,
                                                 reasoningOff: ["reasoning": .object(["enabled": .bool(false)])])))
        case .openAI:
            ProviderSpec(title: "OpenAI", defaultModel: "gpt-6-luna", timeout: .seconds(7), speedNote: nil,
                         transport: .api(APISpec(endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!,
                                                 keyPage: URL(string: "https://platform.openai.com/api-keys")!,
                                                 reasoningOff: ["reasoning_effort": .string("minimal")])))
        case .claudeCode:
            ProviderSpec(title: "Claude Code", defaultModel: "haiku", timeout: .seconds(20), speedNote: "ประมาณ 2 วินาที",
                         transport: .cli(.claude))
        case .codex:
            ProviderSpec(title: "Codex", defaultModel: "gpt-6-luna", timeout: .seconds(20), speedNote: "ช้า ประมาณ 15 วินาที",
                         transport: .cli(.codex))
        case .antigravity:
            ProviderSpec(title: "Antigravity", defaultModel: "gemini-4-hydrogen-low", timeout: .seconds(20),
                         speedNote: "ประมาณ 6 วินาที", transport: .cli(.agy))
        }
    }
}

public struct ProviderSpec: Sendable {
    public enum Transport: Sendable {
        case api(APISpec)
        case cli(CLITool)
    }

    public let title: String
    public let defaultModel: String
    /// After this the raw text is pasted with "เรียบเรียงไม่ทัน". Not a setting (owner decision).
    public let timeout: Duration
    public let speedNote: String?
    public let transport: Transport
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
public enum CLITool: String, Sendable {
    case claude, codex, agy

    public var binary: String { rawValue }

    /// The measured command lines (grounding.md), with only the text and the instructions in them.
    public func invocation(model: String, prompt: PolishPrompt) -> CLIInvocation {
        switch self {
        case .claude:
            CLIInvocation(arguments: [
                "-p", "--model", model, "--system-prompt", prompt.system, "--tools", "", "--no-session-persistence",
                "--setting-sources", "", "--strict-mcp-config", "--disable-slash-commands",
            ].map(CLIArg.text), stdin: prompt.user)
        case .codex:
            CLIInvocation(arguments: [
                .text("exec"), .text("-m"), .text(model), .text("-c"), .text(#"model_reasoning_effort="low""#),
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

    /// The answer, from what the process left behind.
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

    /// Reads the status command's output: `claude auth status` prints JSON with `loggedIn`; `codex login status`
    /// exits 0 and says "Logged in" (on stderr).
    public func readiness(status result: CLIResult) -> PolishReadiness {
        let loggedIn: Bool
        switch self {
        case .claude:
            struct Status: Decodable { let loggedIn: Bool }
            loggedIn = (try? JSONDecoder().decode(Status.self, from: Data(result.stdout.utf8)))?.loggedIn ?? false
        case .codex:
            loggedIn = result.exitCode == 0 && (result.stdout + result.stderr).contains("Logged in")
        case .agy:
            return .readyUnverified(binary: binary)
        }
        return loggedIn ? .ready(binary: binary) : .loggedOut(binary: binary)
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

/// Whether เรียบเรียง can run, as the settings pane shows it.
public enum PolishReadiness: Equatable, Sendable {
    case needsProvider
    case needsKey
    case notInstalled(binary: String)
    case loggedOut(binary: String)
    /// An API key is saved (binary nil), or the CLI said the user is logged in.
    case ready(binary: String?)
    /// Found, but the CLI has no way to ask whether the user is logged in.
    case readyUnverified(binary: String)

    public var statusLine: String {
        switch self {
        case .needsProvider: "ยังไม่ได้เลือกบริการ"
        case .needsKey: "ยังไม่ได้ใส่คีย์ API"
        case .notInstalled(let binary): "ยังไม่ได้ติดตั้ง \(binary)"
        case .loggedOut(let binary): "ยังไม่ได้เข้าสู่ระบบ \(binary)"
        case .ready(nil): "ใส่คีย์แล้ว"
        case .ready(let binary?): "พบ \(binary) ในเครื่อง ✓ เข้าสู่ระบบแล้ว"
        case .readyUnverified(let binary): "พบ \(binary) ในเครื่อง"
        }
    }

    /// Something the user has to fix before เรียบเรียง works.
    public var isProblem: Bool {
        switch self {
        case .needsKey, .notInstalled, .loggedOut: true
        case .needsProvider, .ready, .readyUnverified: false
        }
    }

    /// Asks the CLI whether it is installed and logged in.
    public static func probe(_ tool: CLITool, with cli: any CLITransport) async -> PolishReadiness {
        guard let arguments = tool.statusArguments else {
            do {
                _ = try await cli.locate(tool.binary)
                return .readyUnverified(binary: tool.binary)
            } catch {
                return .notInstalled(binary: tool.binary)
            }
        }
        do {
            return tool.readiness(status: try await cli.run(CLIInvocation(arguments: arguments.map(CLIArg.text), stdin: nil),
                                                             binary: tool.binary))
        } catch {
            return .notInstalled(binary: tool.binary)
        }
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
