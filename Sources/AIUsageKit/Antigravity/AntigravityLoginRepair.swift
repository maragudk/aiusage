/// Lets the Antigravity CLI renew its own expired login, then checks the login it left.
///
/// It runs `AntigravityTokenRefresh`. If the refresh token no longer works, the check records that, so the panel
/// asks the user to run `agy` and log in.
struct AntigravityLoginRepair: Sendable {
    let refresh: AntigravityTokenRefresh
    /// Checks the login after the refresh, given how `agy` ended, and returns whether the server accepts it.
    let checkLogin: @Sendable (_ agyResult: CommandResult) async -> Bool

    func run(progress: @escaping @Sendable (String) -> Void) async {
        progress("Asking Antigravity to refresh its login…")
        let result = await refresh.run()
        let isValid = await checkLogin(result)
        Log.login.notice("agy login valid=\(isValid, privacy: .public)")
    }
}
