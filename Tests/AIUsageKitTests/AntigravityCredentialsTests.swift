import Foundation
import Testing

@testable import AIUsageKit

/// Decodes credentials from test strings. Nothing here touches the real Keychain or `~/.gemini`.
final class AntigravityCredentialsTests {
    /// A home directory of this test's own, with token files only where a test writes them.
    private let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let now = Date(timeIntervalSince1970: 1_795_600_000)
    private let json = #"{"token": {"access_token": "test-access-token", "token_type": "Bearer", "refresh_token": "test-refresh", "expiry": "2026-11-24T11:57:21.411177+01:00", "expires_in": 3599}, "auth_method": "consumer"}"#

    private func keyringValue(_ json: String) -> Data {
        Data(("go-keyring-base64:" + Data(json.utf8).base64EncodedString() + "\n").utf8)
    }

    @Test
    func `decodes the go-keyring value that agy stores in the Keychain`() throws {
        let credentials = try AntigravityCredentials.parse(keyringValue(json))

        #expect(credentials.accessToken == "test-access-token")
        #expect(credentials.expiresAt == (try Fixture.date("2026-11-24T10:57:21.411177Z")))
    }

    @Test
    func `decodes the older hex go-keyring value`() throws {
        let hex = Data(json.utf8).map { String(format: "%02x", $0) }.joined()
        let credentials = try AntigravityCredentials.parse(Data("go-keyring-encoded:\(hex)".utf8))
        #expect(credentials.accessToken == "test-access-token")
    }

    @Test
    func `decodes plain JSON, as in the token file`() throws {
        let credentials = try AntigravityCredentials.parse(Data((json + "\n").utf8))
        #expect(credentials.accessToken == "test-access-token")
    }

    @Test
    func `decodes a bare token object`() throws {
        let credentials = try AntigravityCredentials.parse(Data(#"{"access_token": "bare", "expiry": "2026-11-24T10:00:00Z"}"#.utf8))
        #expect(credentials.accessToken == "bare")
        #expect(credentials.expiresAt == (try Fixture.date("2026-11-24T10:00:00Z")))
    }

    @Test(arguments: [
        #"{"token": {"access_token": "t"}}"#,
        #"{"token": {"access_token": "t", "expiry": "0001-01-01T00:00:00Z"}}"#,
        #"{"token": {"access_token": "t", "expiry": "soon"}}"#,
    ])
    func `a missing or zero expiry means no known expiry`(json: String) throws {
        let credentials = try AntigravityCredentials.parse(Data(json.utf8))
        #expect(credentials.expiresAt == nil)
        #expect(!credentials.isExpired(at: now))
    }

    @Test(arguments: [
        "go-keyring-base64:not base64!",
        "go-keyring-encoded:not hex",
        "go-keyring-base64:" + Data("not json".utf8).base64EncodedString(),
        #"{"token": {"access_token": ""}}"#,
        #"{"token": {"refresh_token": "r"}}"#,
        #"{"auth_method": "consumer"}"#,
        "",
    ])
    func `values without an access token mean not logged in`(value: String) {
        #expect(throws: UsageError.notLoggedIn(AntigravityCredentials.notLoggedInMessage)) {
            try AntigravityCredentials.parse(Data(value.utf8))
        }
    }

    @Test
    func `a token is expired from its expiry on`() throws {
        let credentials = try AntigravityCredentials.parse(keyringValue(json))
        let expiry = try #require(credentials.expiresAt)

        #expect(!credentials.isExpired(at: expiry.addingTimeInterval(-1)))
        #expect(credentials.isExpired(at: expiry))
    }

    @Test
    func `decodes the unified login that agy 1.6 stores in the Keychain`() throws {
        let credentials = try AntigravityCredentials.parse(keyringValue(String(decoding: try Fixture.data("antigravity-login-unified"), as: UTF8.self)))

        #expect(credentials.accessToken == "fake-unified-access-token")
        #expect(credentials.expiresAt == (try Fixture.date("2026-12-17T21:00:01.702461Z")))
    }

    deinit {
        try? FileManager.default.removeItem(at: home)
    }

    /// The locations in this test's home, with the token files that `present` names, holding `json`.
    private func locations(present: [String] = []) throws -> [AntigravityCredentials.Location] {
        let locations = AntigravityCredentials.locations(home: home)
        for location in locations where present.contains(location.keychainAccount) {
            try FileManager.default.createDirectory(at: location.tokenFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(json.replacingOccurrences(of: "test-access-token", with: "file-\(location.keychainAccount)").utf8).write(to: location.tokenFile)
        }
        return locations
    }

    private func arguments(_ account: String) -> [String] {
        ["find-generic-password", "-s", "gemini", "-a", account, "-w"]
    }

    @Test
    func `reads the unified item that agy 1.6 keeps first`() async throws {
        let runner = FakeRunner(results: [.exited(status: 0, output: keyringValue(json))])
        let login = try await AntigravityCredentials.read(locations: try locations(present: ["antigravity-unified", "antigravity"]), run: runner.run)

        #expect(login.store == .keychain)
        #expect(login.isUnified)
        #expect(try AntigravityCredentials.parse(login.data).accessToken == "test-access-token")
        #expect(runner.calls.map(\.arguments) == [arguments("antigravity-unified")])
        #expect(runner.calls.first?.executable.path == "/usr/bin/security")
        #expect(runner.calls.first?.timeout == .seconds(60))
    }

    @Test
    func `falls back to the older antigravity item`() async throws {
        let runner = FakeRunner(results: [.exited(status: 44, output: Data()), .exited(status: 0, output: keyringValue(json))])
        let login = try await AntigravityCredentials.read(locations: try locations(), run: runner.run)

        #expect(login.store == .keychain)
        #expect(!login.isUnified)
        #expect(try AntigravityCredentials.parse(login.data).accessToken == "test-access-token")
        #expect(runner.calls.map(\.arguments) == [arguments("antigravity-unified"), arguments("antigravity")])
    }

    @Test
    func `the unified token file wins over the older Keychain item`() async throws {
        let runner = FakeRunner(results: [.exited(status: 44, output: Data()), .exited(status: 0, output: keyringValue(json))])
        let login = try await AntigravityCredentials.read(locations: try locations(present: ["antigravity-unified", "antigravity"]), run: runner.run)

        #expect(login.store == .tokenFile)
        #expect(login.isUnified)
        #expect(try AntigravityCredentials.parse(login.data).accessToken == "file-antigravity-unified")
        #expect(runner.calls.map(\.arguments) == [arguments("antigravity-unified")])
    }

    @Test
    func `falls back to the older token file when the Keychain has no item`() async throws {
        let runner = FakeRunner(results: [.exited(status: 44, output: Data()), .exited(status: 44, output: Data())])
        let login = try await AntigravityCredentials.read(locations: try locations(present: ["antigravity"]), run: runner.run)

        #expect(login.store == .tokenFile)
        #expect(!login.isUnified)
        #expect(try AntigravityCredentials.parse(login.data).accessToken == "file-antigravity")
        #expect(runner.calls.map(\.arguments) == [arguments("antigravity-unified"), arguments("antigravity")])
    }

    @Test
    func `no Keychain item and no token file means not logged in`() async throws {
        let runner = FakeRunner(results: [.exited(status: 44, output: Data()), .exited(status: 44, output: Data())])
        let locations = try locations()
        await #expect(throws: UsageError.notLoggedIn(AntigravityCredentials.notLoggedInMessage)) {
            try await AntigravityCredentials.read(locations: locations, run: runner.run)
        }
    }

    @Test
    func `other Keychain errors don't fall back to another store`() async throws {
        let runner = FakeRunner(results: [.timedOut, .exited(status: 0, output: keyringValue(json))])
        let locations = try locations(present: ["antigravity-unified", "antigravity"])
        await #expect(throws: UsageError.keychainTimedOut) {
            try await AntigravityCredentials.read(locations: locations, run: runner.run)
        }
        #expect(runner.calls.count == 1)
    }

    @Test
    func `agy 1.6 keeps its login under the unified names, and older versions under the plain ones`() {
        let locations = AntigravityCredentials.locations(home: URL(filePath: "/Users/someone"))
        #expect(locations == [
            .init(keychainAccount: "antigravity-unified", tokenFile: URL(filePath: "/Users/someone/.gemini/antigravity-cli/antigravity-oauth-token-unified"), isUnified: true),
            .init(keychainAccount: "antigravity", tokenFile: URL(filePath: "/Users/someone/.gemini/antigravity-cli/antigravity-oauth-token"), isUnified: false),
        ])
    }

    @Test
    func `CLI candidates are in the documented order`() {
        let home = URL(filePath: "/Users/someone")
        #expect(AntigravityHome.cliCandidates(home: home).map(\.path) == [
            "/Users/someone/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
        ])
    }
}
