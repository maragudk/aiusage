import Foundation

/// Lets the Codex CLI fix its own expired login. Opens a browser when step 1 isn't enough, so it only runs when the
/// user asks for it.
///
/// 1. Runs `CodexTokenRefresh`, which asks `codex app-server` to refresh the token.
/// 2. If the server still rejects the login after that, for example because the refresh token has expired
///    too, it runs `codex login`, which opens the browser sign-in, and waits for it to exit.
///
/// Nothing here calls the OpenAI token endpoint or writes `auth.json`.
/// Process output is discarded and never logged, because it can contain account details.
struct CodexLoginRepair: Sendable {
    let refresh: CodexTokenRefresh
    /// Whether the server accepts the login now in `auth.json`.
    let isLoginValid: @Sendable () async -> Bool
    let loginTimeout: Duration

    init(
        codex: URL,
        version: String,
        isLoginValid: @escaping @Sendable () async -> Bool,
        refreshTimeout: Duration = .seconds(30),
        loginTimeout: Duration = .seconds(10 * 60)
    ) {
        refresh = CodexTokenRefresh(codex: codex, version: version, timeout: refreshTimeout)
        self.isLoginValid = isLoginValid
        self.loginTimeout = loginTimeout
    }

    func run(progress: @escaping @Sendable (String) -> Void) async {
        progress("Asking Codex to refresh its login…")
        _ = await refresh.run()
        let isValid = await isLoginValid()
        Log.login.notice("codex login valid=\(isValid, privacy: .public)")
        guard !isValid else {
            return
        }

        progress("Finish signing in to Codex in your browser…")
        let status = await runLogin()
        Log.login.notice("codex login exited status=\(status, privacy: .public)")
    }

    /// Runs `codex login`, which opens the browser sign-in, and returns its exit status.
    private func runLogin() async -> Int32 {
        let process = Process()
        process.executableURL = refresh.codex
        process.arguments = ["login"]
        process.environment = CodexHome.environment(for: refresh.codex)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let (exited, exitContinuation) = ChildProcess.exitStatus(of: process)
        do {
            try process.run()
        } catch {
            exitContinuation.finish()
            Log.login.error("could not start codex login")
            return -1
        }
        let watchdog = ChildProcess.terminate(process, after: loginTimeout)
        defer { watchdog.cancel() }
        return await exited.value
    }
}
