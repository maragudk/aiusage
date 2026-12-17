import Foundation
import Synchronization

/// Antigravity CLI (`agy`) quota, read with the OAuth login that `agy` keeps in the login Keychain or its token file.
///
/// The login is re-read on every fetch and never written. The access token lasts an hour, and only `agy`
/// renews it, while it runs. The app doesn't renew it, because that would need Antigravity's OAuth client
/// secret. When the token has expired, `loginRepair` lets `agy` renew it.
public struct AntigravityProvider: UsageProvider {
    /// The endpoint for the login of `agy` before 1.6, which those versions use. The production host
    /// `cloudcode-pa.googleapis.com` answers too, but with untouched counters: every bucket full, resetting one
    /// window from now. So the app doesn't fall back to it.
    static let endpoint = URL(string: "https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary")!
    /// The endpoint for agy 1.6's unified login, which `agy usage` uses. For that login, `endpoint` answers with one
    /// bucket per model, each without a window or a reset time.
    static let unifiedEndpoint = URL(string: "https://aicode.googleapis.com/v1alpha/remote:getUserQuotaSummary")!
    static let expiredMessage = "Antigravity login expired."
    static let refreshFailedMessage = "Antigravity couldn't refresh its login. Run agy in Terminal and log in again."
    static let noSubscriptionMessage = "Google reports no Antigravity subscription for this account."

    /// The client identity of Antigravity's hub. With another User-Agent, `endpoint` answers 403
    /// `SUBSCRIPTION_REQUIRED`, even for a paid plan, and `unifiedEndpoint` answers 403 `PERMISSION_DENIED`.
    static let userAgent: String = {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "amd64"
        #endif
        return "antigravity/hub/2.24.0 (aidev_client; os_type=darwin; arch=\(arch))"
    }()

    public let id = "antigravity"
    public let name = "Antigravity"

    private let http: any HTTPClient
    private let readCredentials: @Sendable () async throws(UsageError) -> AntigravityCredentials.StoredLogin
    private let tokenFiles: [URL]
    private let locateAgy: @Sendable () -> URL?
    private let now: @Sendable () -> Date
    private let run: AntigravityTokenRefresh.Runner
    /// The expiry of the login that `agy` last failed to refresh, so the panel can say to log in again.
    private let failedRefresh = FailedRefresh()
    /// Where the last login was read from, so that `agy` refreshes the same store.
    private let lastStore = LastStore()

    public init(http: any HTTPClient = URLSessionHTTPClient.shared) {
        // At most one Keychain read in flight, so overlapping fetches can't stack two Keychain prompts.
        let reads = SingleFlight<Result<AntigravityCredentials.StoredLogin, UsageError>>()
        let locations = AntigravityCredentials.locations()
        self.init(
            http: http,
            readCredentials: { () async throws(UsageError) in
                try await reads.run {
                    do throws(UsageError) {
                        return .success(try await AntigravityCredentials.read(locations: locations))
                    } catch {
                        return .failure(error)
                    }
                }.get()
            },
            tokenFiles: locations.map(\.tokenFile),
            locateAgy: { AntigravityHome.locateCLI() },
            now: { Date() }
        )
    }

    init(
        http: any HTTPClient,
        readCredentials: @escaping @Sendable () async throws(UsageError) -> AntigravityCredentials.StoredLogin,
        tokenFiles: [URL],
        locateAgy: @escaping @Sendable () -> URL?,
        now: @escaping @Sendable () -> Date,
        run: @escaping AntigravityTokenRefresh.Runner = Command.run
    ) {
        self.http = http
        self.readCredentials = readCredentials
        self.tokenFiles = tokenFiles
        self.locateAgy = locateAgy
        self.now = now
        self.run = run
    }

    /// Whether `agy` is installed or one of its token files exists. The Keychain isn't checked here, because this
    /// property is synchronous and a Keychain read can wait on a prompt.
    public var isAvailable: Bool {
        locateAgy() != nil || tokenFiles.contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    public var loginRepair: LoginRepair? {
        guard let agy = locateAgy() else {
            return nil
        }
        let repair = AntigravityLoginRepair(
            refresh: refresh(agy: agy),
            checkLogin: { [self] in await checkLoginAfterRefresh(agyResult: $0) }
        )
        return LoginRepair(
            title: "Refresh Antigravity login",
            help: "Runs agy models, which lets agy refresh its own login. It doesn't use any of your Antigravity quota.",
            perform: repair.run
        )
    }

    /// Runs `agy models`, which renews the login without a browser. Doesn't check the login afterwards.
    public var loginRefresh: LoginRefresh? {
        guard let agy = locateAgy() else {
            return nil
        }
        let refresh = refresh(agy: agy)
        return LoginRefresh(failureMessage: Self.refreshFailedMessage) {
            _ = await refresh.run()
        }
    }

    private func refresh(agy: URL) -> AntigravityTokenRefresh {
        AntigravityTokenRefresh(agy: agy, refreshesTokenFile: { [lastStore] in lastStore.get() == .tokenFile }, runCommand: run)
    }

    public func fetchLimits() async throws(UsageError) -> [UsageLimit] {
        let (credentials, isUnified) = try await read()
        do {
            return try await fetchLimits(with: credentials, isUnified: isUnified)
        } catch .loginExpired where failedRefresh.matches(credentials) {
            throw .loginExpired(Self.refreshFailedMessage)
        }
    }

    private func fetchLimits(with credentials: AntigravityCredentials, isUnified: Bool) async throws(UsageError) -> [UsageLimit] {
        if credentials.isExpired(at: now()) {
            throw .loginExpired(Self.expiredMessage)
        }
        var request: URLRequest
        if isUnified {
            request = URLRequest(url: Self.unifiedEndpoint)
        } else {
            request = URLRequest(url: Self.endpoint)
            request.httpMethod = "POST"
            request.httpBody = Data("{}".utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let data = try await http.fetch(request, provider: id, expiredMessage: Self.expiredMessage, providerError: Self.error(status:body:))
        return try AntigravityUsageParser.parse(data)
    }

    /// A 403 whose error details have the reason `SUBSCRIPTION_REQUIRED` means the account has no quota to show.
    static func error(status: Int, body: Data) -> UsageError? {
        guard status == 403,
              let response = try? JSONDecoder().decode(ErrorResponse.self, from: body),
              response.error?.details?.contains(where: { $0.value?.reason == "SUBSCRIPTION_REQUIRED" }) == true
        else {
            return nil
        }
        return .unsupported(noSubscriptionMessage)
    }

    /// Checks the login that `agy` left after a refresh. If the server still rejects it, remembers that, so the
    /// panel says to log in with `agy` instead of offering only the same refresh.
    ///
    /// Only login failures count as rejection. A network or server error says nothing about the login, and nor
    /// does an `agy` run that timed out or didn't start, so then the panel keeps the usual expiry message.
    func checkLoginAfterRefresh(agyResult: CommandResult) async -> Bool {
        let credentials: AntigravityCredentials
        let isUnified: Bool
        do {
            (credentials, isUnified) = try await read()
        } catch {
            return !Self.isLoginRejection(error)
        }
        do {
            _ = try await fetchLimits(with: credentials, isUnified: isUnified)
        } catch {
            if case .loginExpired = error, case .exited = agyResult {
                failedRefresh.record(credentials)
            }
            return !Self.isLoginRejection(error)
        }
        failedRefresh.clear()
        return true
    }

    /// The stored login and whether it is the unified one, remembering where it was read from.
    private func read() async throws(UsageError) -> (credentials: AntigravityCredentials, isUnified: Bool) {
        let login = try await readCredentials()
        lastStore.set(login.store)
        return (try AntigravityCredentials.parse(login.data), login.isUnified)
    }

    private static func isLoginRejection(_ error: UsageError) -> Bool {
        switch error {
        case .loginExpired, .notLoggedIn:
            true
        case .unsupported, .keychainDenied, .keychainReadFailed, .keychainTimedOut, .keychainToolFailed,
             .rateLimited, .server, .http, .network, .invalidResponse:
            false
        }
    }

    private struct ErrorResponse: Decodable {
        let error: Body?

        struct Body: Decodable {
            let details: [Lossy<Detail>]?
        }

        struct Detail: Decodable {
            let reason: String?
        }
    }
}

/// The expiry of the login that a refresh failed for. A login with another expiry is a new one.
private final class FailedRefresh: Sendable {
    private struct Login: Equatable {
        let expiresAt: Date?
    }

    private let login = Mutex<Login?>(nil)

    func record(_ credentials: AntigravityCredentials) {
        login.withLock { $0 = Login(expiresAt: credentials.expiresAt) }
    }

    func clear() {
        login.withLock { $0 = nil }
    }

    func matches(_ credentials: AntigravityCredentials) -> Bool {
        login.withLock { $0 == Login(expiresAt: credentials.expiresAt) }
    }
}

/// Where the last login was read from. Before the first read, that's the Keychain, where `agy` normally keeps it.
private final class LastStore: Sendable {
    private let store = Mutex(AntigravityCredentials.Store.keychain)

    func set(_ newValue: AntigravityCredentials.Store) {
        store.withLock { $0 = newValue }
    }

    func get() -> AntigravityCredentials.Store {
        store.withLock { $0 }
    }
}
