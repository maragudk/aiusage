/// A source of usage limits, such as an AI subscription.
///
/// To add a provider, write one new type that conforms to this protocol and add it to the app's provider list.
public protocol UsageProvider: Sendable {
    /// A stable lowercase identifier, used in logs.
    var id: String { get }

    /// The name shown as the section title, like "Claude".
    var name: String { get }

    /// Whether the provider is set up on this Mac. Providers that aren't are hidden.
    var isAvailable: Bool { get }

    /// An action that lets the owning tool repair an expired login, or nil if there is none.
    var loginRepair: LoginRepair? { get }

    /// A refresh that lets the owning tool renew an expired login without the user, or nil if there is none.
    var loginRefresh: LoginRefresh? { get }

    /// Fetches every limit the provider reports.
    func fetchLimits() async throws(UsageError) -> [UsageLimit]
}

/// A user-triggered action that lets a provider's owning tool fix its own login.
public struct LoginRepair: Sendable {
    /// The button title, like "Refresh Codex login".
    public let title: String

    /// A tooltip that says what the button will do.
    public let help: String

    /// Runs the repair. It reports short status messages through `progress` while it works.
    public let perform: @Sendable (_ progress: @escaping @Sendable (String) -> Void) async -> Void

    public init(title: String, help: String, perform: @escaping @Sendable (_ progress: @escaping @Sendable (String) -> Void) async -> Void) {
        self.title = title
        self.help = help
        self.perform = perform
    }
}

/// Lets a provider's owning tool renew its own expired login without the user: it never opens a browser or asks for
/// anything, and it uses none of the subscription's quota. The command-line tool runs it on its own; the app doesn't.
public struct LoginRefresh: Sendable {
    /// What to tell the user when the login is still expired after the refresh, like "Run agy and log in again."
    public let failureMessage: String

    /// Runs the refresh. It returns when the owning tool has finished, whether or not that worked.
    public let perform: @Sendable () async -> Void

    public init(failureMessage: String, perform: @escaping @Sendable () async -> Void) {
        self.failureMessage = failureMessage
        self.perform = perform
    }
}

extension UsageProvider {
    /// Fetches every limit, and when the login has expired, runs the provider's login refresh and tries once more.
    ///
    /// A login that is still expired after the refresh throws `loginExpired` with the refresh's failure message, so
    /// the message says what the user has to do.
    public func fetchLimitsRefreshingLogin() async throws(UsageError) -> [UsageLimit] {
        do {
            return try await fetchLimits()
        } catch .loginExpired(let message) {
            guard let refresh = loginRefresh else {
                throw .loginExpired(message)
            }
            Log.login.notice("login refresh started provider=\(id, privacy: .public)")
            await refresh.perform()
            do {
                return try await fetchLimits()
            } catch .loginExpired {
                Log.login.notice("login refresh failed provider=\(id, privacy: .public)")
                throw .loginExpired(refresh.failureMessage)
            }
        }
    }
}
