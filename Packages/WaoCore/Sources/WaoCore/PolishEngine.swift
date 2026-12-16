import Foundation

/// Sends a chat-completions request. Throws only for the network; an HTTP error is a status.
public protocol ChatTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

/// Runs a CLI as the user. On task cancellation it stops the process.
public protocol CLITransport: Sendable {
    /// Throws `.notInstalled` when the program is not on the Mac; an exit with an error is a result, not a throw.
    func run(_ call: CLIInvocation, tool: CLITool) async throws(PolishFailure) -> CLIResult
    /// The program's path: the one the user typed, else the one in their PATH. Throws `.notInstalled`.
    func locate(_ tool: CLITool) async throws(PolishFailure) -> String
}

public struct URLSessionChatTransport: ChatTransport {
    let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// One polish, start to end: the transport raced against the provider's time limit, failures mapped, the answer
/// judged. Never throws, so whoever calls it always has text to paste.
public struct PolishEngine: Sendable {
    let provider: PolishProvider
    let codexEffort: String?
    let model: String
    let apiKey: String?
    let chat: any ChatTransport
    let cli: any CLITransport
    var timeout: Duration

    public init(provider: PolishProvider, model: String, apiKey: String?, chat: any ChatTransport, cli: any CLITransport, codexEffort: String? = "low") {
        self.codexEffort = codexEffort
        self.provider = provider
        self.model = model
        self.apiKey = apiKey
        self.chat = chat
        self.cli = cli
        timeout = provider.spec.timeout
    }

    public func polish(_ prompt: PolishPrompt) async -> PolishOutcome {
        if case .api = provider.spec.transport, apiKey?.isEmpty ?? true { return .fellBack(.notConfigured) }
        let timeout = timeout
        let answer = await withTaskGroup(of: Result<String, PolishFailure>?.self) { group in
            group.addTask { await ask(prompt) }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        if Task.isCancelled { return .cancelled }
        switch answer {
        case nil: return .fellBack(.timedOut)
        case .failure(let failure): return .fellBack(.failed(failure))
        case .success(let reply): return PolishReply.judge(reply: reply, raw: prompt.text)
        }
    }

    private func ask(_ prompt: PolishPrompt) async -> Result<String, PolishFailure> {
        switch provider.spec.transport {
        case .api(let api): await askAPI(api, prompt: prompt)
        case .cli(let tool): await askCLI(tool, prompt: prompt)
        }
    }

    private func askAPI(_ api: APISpec, prompt: PolishPrompt) async -> Result<String, PolishFailure> {
        var options = APISpec.Options()
        while true {
            let status: Int, body: Data
            do {
                (body, status) = try await chat.send(api.request(model: model, prompt: prompt, key: apiKey ?? "", options: options))
            } catch {
                return .failure(.offline)
            }
            switch APISpec.reply(status: status, body: body, sent: options) {
            case .text(let text): return .success(text)
            case .failed(let failure): return .failure(failure)
            case .retry(let fewer): options = fewer
            }
        }
    }

    private func askCLI(_ tool: CLITool, prompt: PolishPrompt) async -> Result<String, PolishFailure> {
        do {
            let result = try await cli.run(tool.invocation(model: model, prompt: prompt, codexEffort: codexEffort), tool: tool)
            return result.exitCode == 0 ? .success(tool.reply(result)) : .failure(tool.failure(result))
        } catch {
            return .failure(error)
        }
    }
}
