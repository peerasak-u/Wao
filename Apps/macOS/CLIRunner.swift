import Darwin
import Foundation
import WaoCore

/// Runs the user's own CLIs (claude, codex, agy) as their login shell would: a GUI app's PATH is only
/// /usr/bin:/bin, and codex and agy are `#!/usr/bin/env node` scripts.
struct CLIRunner: CLITransport {
    /// The paths the user typed; a CLI not in it is looked up in the login shell's PATH.
    var programs: [CLITool: String] = [:]
    var shell = LoginShell.shared

    /// A typed path that is not an executable file is not replaced by the one in the PATH: the user would not know
    /// which ran.
    func locate(_ tool: CLITool) async throws(PolishFailure) -> String {
        if let typed = programs[tool] {
            let path = NSString(string: typed).expandingTildeInPath
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue,
                  FileManager.default.isExecutableFile(atPath: path) else { throw .notInstalled(binary: typed) }
            return path
        }
        guard let path = await shell.find(tool.binary) else { throw .notInstalled(binary: tool.binary) }
        return path
    }

    func run(_ call: CLIInvocation, tool: CLITool) async throws(PolishFailure) -> CLIResult {
        let path = try await locate(tool)
        let environment = await shell.environment()
        let outputFile = call.arguments.contains(.outputFile)
            ? FileManager.default.temporaryDirectory.appending(path: "wao-polish-\(UUID().uuidString).txt") : nil
        defer { if let outputFile { try? FileManager.default.removeItem(at: outputFile) } }
        let arguments = call.arguments.map { argument in
            switch argument {
            case .text(let text): text
            case .outputFile: outputFile?.path ?? ""
            }
        }
        let child: Child
        do {
            child = try Child(path: path, arguments: arguments, environment: environment, stdin: call.stdin)
        } catch {
            throw .exited(code: -1, message: error.localizedDescription)
        }
        let code = await withTaskCancellationHandler {
            await child.exit()
        } onCancel: {
            child.stop()
        }
        return CLIResult(exitCode: code, stdout: await child.stdout(), stderr: await child.stderr(),
                         outputFile: outputFile.flatMap { try? String(contentsOf: $0, encoding: .utf8) })
    }
}

/// The login shell's PATH, asked once and again whenever a CLI is not found (the user may have just installed it).
actor LoginShell {
    static let shared = LoginShell()

    /// Where installers put CLIs, for a shell that fails or prints no PATH.
    private static let fallbacks = ["~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "~/.npm-global/bin", "~/.bun/bin",
                                    "~/.claude/local", "~/.antigravity/antigravity/bin"].map { NSString(string: $0).expandingTildeInPath }

    private var path: [String]?

    func find(_ binary: String) async -> String? {
        if let found = search(binary, in: await directories()) { return found }
        path = nil
        return search(binary, in: await directories())
    }

    /// The app's environment with the login shell's PATH, and HOME and USER, which claude needs to find its login.
    func environment() async -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = await directories().joined(separator: ":")
        environment["HOME"] = NSHomeDirectory()
        environment["USER"] = NSUserName()
        return environment
    }

    private func directories() async -> [String] {
        if let path { return path }
        let login = await Self.askLoginShell()
        var seen = Set<String>()
        let found = (login + Self.fallbacks + ["/usr/bin", "/bin"]).filter { !$0.isEmpty && seen.insert($0).inserted }
        path = found
        return found
    }

    private func search(_ binary: String, in directories: [String]) -> String? {
        directories.lazy.map { "\($0)/\(binary)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Interactive as well as login, so .zshrc runs: that is where Antigravity's installer, nvm and mise put their PATH.
    /// It takes about 50 ms; a profile that hangs gets two seconds.
    private static func askLoginShell() async -> [String] {
        guard let child = try? Child(path: "/bin/zsh", arguments: ["-ilc", #"print -r -- "$PATH""#],
                                     environment: ["HOME": NSHomeDirectory(), "USER": NSUserName()], stdin: nil)
        else { return [] }
        let stop = Task {
            try await Task.sleep(for: .seconds(2))
            child.stop()
        }
        let code = await child.exit()
        stop.cancel()
        guard code == 0 else { return [] }
        // A profile can print its own lines first.
        let last = await child.stdout().split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        return last.components(separatedBy: ":")
    }
}

/// A process in its own process group, so stopping it also stops whatever it started (node, its workers).
private final class Child: Sendable {
    private let pid: pid_t
    private let output: Task<Data, Never>
    private let errors: Task<Data, Never>
    private let exited: Task<Int32, Never>

    init(path: String, arguments: [String], environment: [String: String], stdin: String?) throws {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)

        let input = Pipe(), output = Pipe(), errors = Pipe()
        if stdin != nil {
            posix_spawn_file_actions_adddup2(&actions, input.fileHandleForReading.fileDescriptor, STDIN_FILENO)
        } else {
            posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        }
        posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, errors.fileHandleForWriting.fileDescriptor, STDERR_FILENO)
        posix_spawn_file_actions_addchdir_np(&actions, NSTemporaryDirectory())

        let argv = ([path] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0)=\($1)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        let status = posix_spawn(&pid, path, &actions, &attributes, argv, envp)
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        try? errors.fileHandleForWriting.close()
        guard status == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(status))
        }
        self.pid = pid
        let child = pid

        let writer = input.fileHandleForWriting
        Task.detached {
            if let stdin { try? writer.write(contentsOf: Data(stdin.utf8)) }
            try? writer.close()
        }
        let read = { (handle: FileHandle) in
            Task.detached { await Self.blocking { (try? handle.readToEnd()) ?? Data() } }
        }
        self.output = read(output.fileHandleForReading)
        self.errors = read(errors.fileHandleForReading)
        exited = Task.detached {
            await Self.blocking {
                var status: Int32 = 0
                while waitpid(child, &status, 0) == -1, errno == EINTR {}
                let signal = status & 0x7F
                return signal == 0 ? (status >> 8) & 0xFF : 128 + signal
            }
        }
    }

    func exit() async -> Int32 { await exited.value }
    func stdout() async -> String { String(decoding: await output.value, as: UTF8.self) }
    func stderr() async -> String { String(decoding: await errors.value, as: UTF8.self) }

    /// SIGTERM to the whole group, SIGKILL half a second later for anything still there.
    func stop() {
        let group = pid
        kill(-group, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { kill(-group, SIGKILL) }
    }

    /// Blocking reads and waits stay off the cooperative thread pool.
    private static func blocking<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: work()) }
        }
    }
}
