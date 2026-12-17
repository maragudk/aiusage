import AIUsageKit
import Foundation
import Synchronization
import Testing

@testable import AIUsageCLI

/// A provider that answers from a script, one result per fetch, and counts its fetches and login refreshes.
private final class FakeProvider: UsageProvider {
    let id: String
    let name: String
    let isAvailable: Bool
    let loginRepair: LoginRepair? = nil
    private let canRefresh: Bool
    private let results: Mutex<[Result<[UsageLimit], UsageError>]>
    private let beforeFetch: @Sendable () async -> Void
    private let fetches = Mutex(0)
    private let refreshes = Mutex(0)

    init(
        id: String,
        isAvailable: Bool = true,
        canRefresh: Bool = false,
        results: [Result<[UsageLimit], UsageError>] = [.success([])],
        beforeFetch: @escaping @Sendable () async -> Void = {}
    ) {
        self.id = id
        name = id.capitalized
        self.isAvailable = isAvailable
        self.canRefresh = canRefresh
        self.results = Mutex(results)
        self.beforeFetch = beforeFetch
    }

    var fetchCount: Int { fetches.withLock { $0 } }
    var refreshCount: Int { refreshes.withLock { $0 } }

    var loginRefresh: LoginRefresh? {
        guard canRefresh else {
            return nil
        }
        return LoginRefresh(failureMessage: "\(name) couldn't refresh its login.") { [self] in
            refreshes.withLock { $0 += 1 }
        }
    }

    func fetchLimits() async throws(UsageError) -> [UsageLimit] {
        fetches.withLock { $0 += 1 }
        await beforeFetch()
        let result = results.withLock { $0.isEmpty ? .failure(.invalidResponse) : $0.removeFirst() }
        return try result.get()
    }
}

/// Lets each caller through only once `count` callers are waiting, or after a deadline.
private final class Barrier: Sendable {
    private let count: Int
    private let arrived = Mutex(0)

    init(count: Int) {
        self.count = count
    }

    /// Returns whether everyone arrived before the deadline.
    @discardableResult
    func wait() async -> Bool {
        arrived.withLock { $0 += 1 }
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if arrived.withLock({ $0 }) >= count {
                return true
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
}

struct UsageCheckTests {
    private let weekly = UsageLimit(name: "Weekly", percentUsed: 42, resetsAt: nil, severity: nil)

    @Test
    func `without names every provider is shown, in the provider order, none of them named`() async {
        let providers = [FakeProvider(id: "claude"), FakeProvider(id: "codex"), FakeProvider(id: "antigravity")]
        let report = await UsageCheck.run(providers: providers, named: [])
        #expect(report.sections.map(\.name) == ["Claude", "Codex", "Antigravity"])
        #expect(report.sections.allSatisfy { !$0.isNamed })
        #expect(providers.allSatisfy { $0.fetchCount == 1 })
    }

    @Test
    func `names select providers, still in the provider order`() async {
        let providers = [FakeProvider(id: "claude"), FakeProvider(id: "codex"), FakeProvider(id: "antigravity")]
        let report = await UsageCheck.run(providers: providers, named: ["antigravity", "claude"])
        #expect(report.sections.map(\.name) == ["Claude", "Antigravity"])
        #expect(report.sections.allSatisfy { $0.isNamed })
        #expect(providers[1].fetchCount == 0)
    }

    @Test
    func `a provider that isn't set up isn't fetched, and is an error only when named`() async {
        let codex = FakeProvider(id: "codex", isAvailable: false)
        let all = await UsageCheck.run(providers: [FakeProvider(id: "claude"), codex], named: [])
        #expect(all.sections.map(\.outcome) == [.limits([]), .notSetUp])
        #expect(all.exitStatus == 0)

        let named = await UsageCheck.run(providers: [FakeProvider(id: "claude"), codex], named: ["codex"])
        #expect(named.sections.map(\.outcome) == [.notSetUp])
        #expect(named.exitStatus == 1)
        #expect(codex.fetchCount == 0)
    }

    @Test
    func `a provider that isn't logged in says so, and is an error only when named`() async {
        let message = "No Antigravity login found. Run agy and log in first."
        let antigravity = FakeProvider(id: "antigravity", canRefresh: true, results: [.failure(.notLoggedIn(message)), .failure(.notLoggedIn(message))])
        let all = await UsageCheck.run(providers: [FakeProvider(id: "claude"), antigravity], named: [])
        #expect(all.sections.map(\.outcome) == [.limits([]), .failed(.notLoggedIn(message))])
        #expect(all.exitStatus == 0)
        #expect(all.text(now: Date()).contains("Antigravity\n  \(message)\n"))

        let named = await UsageCheck.run(providers: [FakeProvider(id: "claude"), antigravity], named: ["antigravity"])
        #expect(named.sections.map(\.outcome) == [.failed(.notLoggedIn(message))])
        #expect(named.exitStatus == 1)
        // Not being logged in isn't an expired login, so there is nothing to refresh.
        #expect(antigravity.refreshCount == 0)
    }

    @Test
    func `one provider's error leaves the others shown`() async {
        let providers = [
            FakeProvider(id: "claude", results: [.failure(.rateLimited(retryAfter: nil))]),
            FakeProvider(id: "codex", results: [.success([weekly])]),
        ]
        let report = await UsageCheck.run(providers: providers, named: [])
        #expect(report.sections.map(\.outcome) == [.failed(.rateLimited(retryAfter: nil)), .limits([weekly])])
        #expect(report.exitStatus == 1)
    }

    @Test
    func `providers are fetched at the same time`() async {
        let barrier = Barrier(count: 3)
        let together = Mutex(true)
        let providers = ["claude", "codex", "antigravity"].map { id in
            FakeProvider(id: id, beforeFetch: {
                let didMeet = await barrier.wait()
                together.withLock { $0 = $0 && didMeet }
            })
        }
        _ = await UsageCheck.run(providers: providers, named: [])
        #expect(together.withLock { $0 })
    }

    @Test
    func `an expired login is refreshed once and fetched once more`() async {
        let codex = FakeProvider(id: "codex", canRefresh: true, results: [.failure(.loginExpired("Codex login expired.")), .success([weekly])])
        let report = await UsageCheck.run(providers: [codex], named: [])
        #expect(report.sections.map(\.outcome) == [.limits([weekly])])
        #expect(codex.fetchCount == 2)
        #expect(codex.refreshCount == 1)
        #expect(report.exitStatus == 0)
    }

    @Test
    func `a login still expired after the refresh is an error that says what to do`() async {
        let codex = FakeProvider(id: "codex", canRefresh: true, results: [.failure(.loginExpired("Codex login expired.")), .failure(.loginExpired("Codex login expired."))])
        let report = await UsageCheck.run(providers: [codex], named: [])
        #expect(report.sections.map(\.outcome) == [.failed(.loginExpired("Codex couldn't refresh its login."))])
        #expect(codex.fetchCount == 2)
        #expect(codex.refreshCount == 1)
        #expect(report.exitStatus == 1)
    }
}
