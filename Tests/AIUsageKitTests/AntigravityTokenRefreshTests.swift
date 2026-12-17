import Foundation
import Testing

@testable import AIUsageKit

struct AntigravityTokenRefreshTests {
    /// The `SSH_TTY` that `agy models` runs with, given the inherited one and whether to renew the token file.
    private func sshTTY(inherited: String?, refreshesTokenFile: Bool) async throws -> String? {
        let runner = FakeRunner(results: [.exited(status: 0, output: Data())])
        let refresh = AntigravityTokenRefresh(
            agy: URL(filePath: "/Users/someone/.local/bin/agy"),
            refreshesTokenFile: { refreshesTokenFile },
            inheritedEnvironment: inherited.map { ["SSH_TTY": $0] } ?? [:],
            runCommand: runner.run
        )
        _ = await refresh.run()
        return try #require(runner.calls.first?.environment)["SSH_TTY"]
    }

    @Test(arguments: [nil, "", "/dev/ttys003"])
    func `renewing the Keychain runs without SSH_TTY`(inherited: String?) async throws {
        #expect(try await sshTTY(inherited: inherited, refreshesTokenFile: false) == nil)
    }

    @Test
    func `renewing the token file keeps the inherited SSH_TTY`() async throws {
        #expect(try await sshTTY(inherited: "/dev/ttys003", refreshesTokenFile: true) == "/dev/ttys003")
    }

    @Test(arguments: [nil, ""])
    func `renewing the token file sets SSH_TTY when it is unset or empty`(inherited: String?) async throws {
        #expect(try await sshTTY(inherited: inherited, refreshesTokenFile: true) == "/dev/tty")
    }
}
