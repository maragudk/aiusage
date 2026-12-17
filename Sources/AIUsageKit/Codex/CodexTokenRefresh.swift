import Foundation

/// Asks a short-lived `codex app-server` to refresh the Codex login: it sends `account/read` with
/// `refreshToken: true`, and Codex then refreshes its stored token with its own single-use refresh token and writes
/// `auth.json` itself. This doesn't start a model turn, so it doesn't spend usage, and it never opens a browser.
///
/// Nothing here calls the OpenAI token endpoint or writes `auth.json`.
/// Process output is discarded and never logged, because it can contain account details.
struct CodexTokenRefresh: Sendable {
    let codex: URL
    /// The version sent as the client info.
    let version: String
    var timeout: Duration = .seconds(30)

    /// Runs the refresh. Returns whether the app server answered the request.
    func run() async -> Bool {
        let process = Process()
        process.executableURL = codex
        process.arguments = ["app-server"]
        process.environment = CodexHome.environment(for: codex)
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let (exited, exitContinuation) = ChildProcess.exitStatus(of: process)

        do {
            try process.run()
        } catch {
            exitContinuation.finish()
            Log.login.error("could not start codex app-server")
            return false
        }

        let watchdog = ChildProcess.terminate(process, after: timeout)
        defer { watchdog.cancel() }

        let writer = input.fileHandleForWriting
        // Writing after the app server has exited must fail with EPIPE rather than kill this process with SIGPIPE.
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        var didAnswer = false
        do {
            try Self.send(Self.initializeRequest(version: version), to: writer)
            for try await line in output.fileHandleForReading.bytes.lines {
                switch Self.responseID(in: line) {
                case 1:
                    try Self.send(#"{"method":"initialized"}"#, to: writer)
                    try Self.send(#"{"id":2,"method":"account/read","params":{"refreshToken":true}}"#, to: writer)
                case 2:
                    didAnswer = true
                default:
                    continue
                }
                if didAnswer {
                    break
                }
            }
        } catch {
            Log.login.error("codex app-server conversation failed")
        }

        // Closing stdin asks the app server to exit. Give it a moment to finish writing auth.json.
        try? writer.close()
        let grace = ChildProcess.terminate(process, after: .seconds(5))
        defer { grace.cancel() }
        _ = await exited.value
        Log.login.notice("codex app-server refresh answered=\(didAnswer, privacy: .public)")
        return didAnswer
    }

    static func initializeRequest(version: String) -> String {
        let request: [String: Any] = [
            "id": 1,
            "method": "initialize",
            "params": ["clientInfo": ["name": "aiusage", "title": "AIUsage", "version": version]],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: request, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// The ID of a JSON-RPC response line, or nil for notifications, server requests and anything else.
    static func responseID(in line: String) -> Int? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              object["method"] == nil
        else {
            return nil
        }
        return object["id"] as? Int
    }

    private static func send(_ line: String, to handle: FileHandle) throws {
        try handle.write(contentsOf: Data((line + "\n").utf8))
    }
}
