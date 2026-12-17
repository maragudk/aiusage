import Foundation
import Synchronization
import Testing

@testable import AIUsageKit

/// Runs the repair against a fake `codex` shell script that speaks just enough of the app-server protocol.
struct CodexLoginRepairTests {
    private let directory: URL
    private let codex: URL
    private let transcript: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        codex = directory.appending(path: "codex")
        transcript = directory.appending(path: "transcript")
        let script = """
            #!/bin/sh
            transcript='\(transcript.path)'
            echo "args: $*" >> "$transcript"
            if [ "$1" = "app-server" ]; then
              while IFS= read -r line; do
                echo "$line" >> "$transcript"
                case "$line" in
                  *'"method":"initialize"'*) echo '{"method":"some/notification","params":{}}'; echo '{"id":1,"result":{}}' ;;
                  *'"method":"account/read"'*) echo '{"id":99,"method":"server/request","params":{}}'; echo '{"id":2,"result":{"account":null}}' ;;
                esac
              done
              echo "app-server stdin closed" >> "$transcript"
            fi
            exit 0
            """
        try Data(script.utf8).write(to: codex)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codex.path)
    }

    private func readTranscript() throws -> [String] {
        try String(contentsOf: transcript, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    @Test
    func `asks the app server to refresh and skips login when that worked`() async throws {
        let repair = CodexLoginRepair(codex: codex, version: "1.2.3", isLoginValid: { true })
        let messages = Mutex<[String]>([])
        await repair.run { message in messages.withLock { $0.append(message) } }

        let lines = try readTranscript()
        #expect(lines.first == "args: app-server")
        #expect(lines.contains { $0.contains(#""method":"initialize""#) && $0.contains(#""id":1"#) && $0.contains(#""version":"1.2.3""#) })
        #expect(lines.contains(#"{"method":"initialized"}"#))
        #expect(lines.contains { $0.contains(#""method":"account/read""#) && $0.contains(#""refreshToken":true"#) && $0.contains(#""id":2"#) })
        #expect(lines.last == "app-server stdin closed")
        #expect(!lines.contains("args: login"))
        #expect(messages.withLock { $0 }.count == 1)
    }

    @Test
    func `falls back to codex login when the token is still expired`() async throws {
        let repair = CodexLoginRepair(codex: codex, version: "1.2.3", isLoginValid: { false })
        let messages = Mutex<[String]>([])
        await repair.run { message in messages.withLock { $0.append(message) } }

        let lines = try readTranscript()
        #expect(lines.first == "args: app-server")
        #expect(lines.last == "args: login")
        #expect(messages.withLock { $0 }.count == 2)
    }

    @Test
    func `the login refresh asks only the app server, and never runs codex login`() async throws {
        // Without a login in auth.json, the repair would go on to run codex login.
        let authFile = directory.appending(path: "auth.json")
        try Data("{}".utf8).write(to: authFile)
        let provider = CodexProvider(http: FakeHTTPClient(status: 401), authFile: authFile, userAgent: "aiusage/test", locateCodex: { [codex] in codex }, now: { Date() })
        let refresh = try #require(provider.loginRefresh)
        #expect(refresh.failureMessage == "Codex couldn't refresh its login. Run codex login in Terminal.")
        await refresh.perform()

        let lines = try readTranscript()
        #expect(lines.first == "args: app-server")
        #expect(lines.contains { $0.contains(#""method":"account/read""#) && $0.contains(#""refreshToken":true"#) })
        #expect(lines.filter { $0.hasPrefix("args: ") } == ["args: app-server"])
    }

    @Test
    func `there is no login refresh without the codex CLI`() {
        let provider = CodexProvider(http: FakeHTTPClient(), authFile: directory.appending(path: "auth.json"), userAgent: "aiusage/test", locateCodex: { nil }, now: { Date() })
        #expect(provider.loginRefresh == nil)
    }

    @Test
    func `survives an app server that exits at once`() async throws {
        let quitter = directory.appending(path: "quitter")
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: quitter)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: quitter.path)

        let repair = CodexLoginRepair(codex: quitter, version: "1", isLoginValid: { true })
        await repair.run { _ in }
    }

    @Test
    func `does nothing harmful when the CLI can't be started`() async {
        let repair = CodexLoginRepair(codex: directory.appending(path: "missing"), version: "1", isLoginValid: { false })
        let messages = Mutex<[String]>([])
        await repair.run { message in messages.withLock { $0.append(message) } }
        #expect(messages.withLock { $0 }.count == 2)
    }

    @Test
    func `gives up on an app server that never answers`() async throws {
        let silent = directory.appending(path: "silent")
        try Data("#!/bin/sh\nexec sleep 30\n".utf8).write(to: silent)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: silent.path)

        let repair = CodexLoginRepair(codex: silent, version: "1", isLoginValid: { true }, refreshTimeout: .milliseconds(300))
        let start = ContinuousClock.now
        await repair.run { _ in }
        #expect(ContinuousClock.now - start < .seconds(10))
    }
    @Test
    func `kills an app server that ignores SIGTERM`() async throws {
        let stubborn = directory.appending(path: "stubborn")
        try Data("#!/bin/sh\ntrap '' TERM\nwhile :; do sleep 0.1; done\n".utf8).write(to: stubborn)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stubborn.path)

        let refresh = CodexTokenRefresh(codex: stubborn, version: "1", timeout: .milliseconds(300))
        #expect(await Self.finishes(within: .seconds(15)) { _ = await refresh.run() })
    }

    /// Whether `operation` returns within `limit`. An operation that hangs is left running, so the test fails
    /// instead of hanging with it.
    private static func finishes(within limit: Duration, _ operation: @escaping @Sendable () async -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            let isResumed = Mutex(false)
            let resume = { @Sendable (value: Bool) in
                if isResumed.withLock({ wasResumed in defer { wasResumed = true }; return !wasResumed }) {
                    continuation.resume(returning: value)
                }
            }
            Task {
                await operation()
                resume(true)
            }
            Task {
                try? await Task.sleep(for: limit)
                resume(false)
            }
        }
    }
}
