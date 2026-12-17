import Foundation
import Synchronization
import Testing

@testable import AIUsageKit

/// A provider that answers from a script, one result per fetch, and counts its fetches and login refreshes.
private final class ScriptedProvider: UsageProvider {
    let id = "scripted"
    let name = "Scripted"
    let isAvailable = true
    let loginRepair: LoginRepair? = nil
    private let canRefresh: Bool
    private let results: Mutex<[Result<[UsageLimit], UsageError>]>
    private let fetches = Mutex(0)
    private let refreshes = Mutex(0)

    init(results: [Result<[UsageLimit], UsageError>], canRefresh: Bool = true) {
        self.results = Mutex(results)
        self.canRefresh = canRefresh
    }

    var fetchCount: Int { fetches.withLock { $0 } }
    var refreshCount: Int { refreshes.withLock { $0 } }

    var loginRefresh: LoginRefresh? {
        guard canRefresh else {
            return nil
        }
        return LoginRefresh(failureMessage: "Still expired. Log in again.") { [self] in
            refreshes.withLock { $0 += 1 }
        }
    }

    func fetchLimits() async throws(UsageError) -> [UsageLimit] {
        fetches.withLock { $0 += 1 }
        let result = results.withLock { $0.isEmpty ? .failure(.loginExpired("Expired.")) : $0.removeFirst() }
        return try result.get()
    }
}

struct LoginRefreshTests {
    private let limit = UsageLimit(name: "Weekly", percentUsed: 42, resetsAt: nil, severity: nil)

    @Test
    func `a fetch that works needs no refresh`() async throws {
        let provider = ScriptedProvider(results: [.success([limit])])
        let limits = try await provider.fetchLimitsRefreshingLogin()
        #expect(limits == [limit])
        #expect(provider.fetchCount == 1)
        #expect(provider.refreshCount == 0)
    }

    @Test
    func `an expired login is refreshed once and the fetch retried once`() async throws {
        let provider = ScriptedProvider(results: [.failure(.loginExpired("Expired.")), .success([limit])])
        let limits = try await provider.fetchLimitsRefreshingLogin()
        #expect(limits == [limit])
        #expect(provider.fetchCount == 2)
        #expect(provider.refreshCount == 1)
    }

    @Test
    func `a login still expired after the refresh says what to do, without another try`() async {
        let provider = ScriptedProvider(results: [.failure(.loginExpired("Expired.")), .failure(.loginExpired("Expired."))])
        await #expect(throws: UsageError.loginExpired("Still expired. Log in again.")) {
            try await provider.fetchLimitsRefreshingLogin()
        }
        #expect(provider.fetchCount == 2)
        #expect(provider.refreshCount == 1)
    }

    @Test
    func `another error on the retry is reported as it is`() async {
        let provider = ScriptedProvider(results: [.failure(.loginExpired("Expired.")), .failure(.network)])
        await #expect(throws: UsageError.network) {
            try await provider.fetchLimitsRefreshingLogin()
        }
        #expect(provider.fetchCount == 2)
    }

    @Test(arguments: [
        UsageError.network, .rateLimited(retryAfter: nil), .notLoggedIn("No login."), .keychainDenied, .server(status: 503),
    ])
    func `other errors don't refresh the login`(error: UsageError) async {
        let provider = ScriptedProvider(results: [.failure(error)])
        await #expect(throws: error) {
            try await provider.fetchLimitsRefreshingLogin()
        }
        #expect(provider.fetchCount == 1)
        #expect(provider.refreshCount == 0)
    }

    @Test
    func `a provider without a login refresh reports the expiry as it is`() async {
        let provider = ScriptedProvider(results: [.failure(.loginExpired("Open the app."))], canRefresh: false)
        await #expect(throws: UsageError.loginExpired("Open the app.")) {
            try await provider.fetchLimitsRefreshingLogin()
        }
        #expect(provider.fetchCount == 1)
    }
}
