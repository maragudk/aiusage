import Foundation

/// Lets the Antigravity CLI renew its own expired login, without a browser.
///
/// It runs `agy models`, which lists the available models. To do that, `agy` renews its access token with its
/// own refresh token and saves the new token where it keeps its login, the Keychain or its token file. Listing
/// models doesn't start a model turn, so it doesn't spend quota.
///
/// `agy` can open a browser sign-in when it can't renew the token. The command runs with failing `open` and
/// `xdg-open` shims first on `PATH` and as `BROWSER`, so it can't, and with auto-update off and a timeout.
///
/// Nothing here calls the Google token endpoint or writes the Keychain item or token file.
/// Process output is discarded and never logged, because it can contain account details.
struct AntigravityTokenRefresh: Sendable {
    /// Runs a command with an environment and working directory, like `Command.run`.
    typealias Runner = @Sendable (
        _ executable: URL,
        _ arguments: [String],
        _ timeout: Duration,
        _ environment: [String: String]?,
        _ currentDirectory: URL?
    ) async -> CommandResult

    let agy: URL
    /// Whether `agy` should renew its token file rather than the Keychain. Asked each time the refresh runs.
    var refreshesTokenFile: @Sendable () -> Bool = { false }
    /// The environment that the command's environment starts from.
    var inheritedEnvironment = ProcessInfo.processInfo.environment
    var timeout: Duration = .seconds(60)
    var runCommand: Runner = Command.run

    private static let shimNames = ["open", "xdg-open"]

    /// Runs `agy models` in a private directory that holds the browser shims, then removes the directory.
    func run() async -> CommandResult {
        let result = await runInShimDirectory()
        Log.login.notice("agy models result=\(Self.describe(result), privacy: .public)")
        return result
    }

    private func runInShimDirectory() async -> CommandResult {
        let directory = FileManager.default.temporaryDirectory.appending(path: "aiusage-agy-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for name in Self.shimNames {
                let shim = directory.appending(path: name)
                try Data("#!/bin/sh\nexit 1\n".utf8).write(to: shim)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shim.path)
            }
        } catch {
            // Without the shims, agy could open a browser, so it doesn't run.
            Log.login.error("could not create the browser shims for agy")
            return .launchFailed
        }
        return await runCommand(agy, ["models"], timeout, environment(shims: directory), directory)
    }

    /// The inherited environment with the shims and the CLI's directory first on `PATH`, followed by the usual
    /// install directories, because the inherited `PATH` may not be a login shell's.
    ///
    /// `agy` before 1.6 keeps its login in the token file when `SSH_TTY` is set and not empty, and in the Keychain
    /// otherwise, so `SSH_TTY` is set only to renew the token file. agy 1.6 chooses its store itself, whatever
    /// `SSH_TTY` says.
    private func environment(shims: URL) -> [String: String] {
        var environment = inheritedEnvironment
        let paths = [shims.path, agy.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        environment["PATH"] = (paths + [environment["PATH"]].compactMap(\.self)).joined(separator: ":")
        environment["BROWSER"] = shims.appending(path: "open").path
        environment["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        if refreshesTokenFile() {
            if environment["SSH_TTY", default: ""].isEmpty {
                environment["SSH_TTY"] = "/dev/tty"
            }
        } else {
            environment["SSH_TTY"] = nil
        }
        return environment
    }

    private static func describe(_ result: CommandResult) -> String {
        switch result {
        case .exited(let status, _): "exited-\(status)"
        case .timedOut: "timedOut"
        case .launchFailed: "launchFailed"
        }
    }
}
