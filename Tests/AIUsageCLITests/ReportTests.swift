import AIUsageKit
import Foundation
import Testing

@testable import AIUsageCLI

struct ReportTests {
    /// Friday 6 November 2026, 13:06 UTC.
    private let now = Date(timeIntervalSince1970: 1_793_970_360)

    private func limit(_ name: String, _ percent: Double, resetsIn seconds: TimeInterval?) -> UsageLimit {
        UsageLimit(name: name, percentUsed: percent, resetsAt: seconds.map { now.addingTimeInterval($0) }, severity: nil)
    }

    private func text(_ sections: [Report.Section]) -> String {
        Report(sections: sections).text(now: now, timeZone: .gmt)
    }

    @Test
    func `limits line up across providers, with percentages right-aligned`() {
        let output = text([
            .init(name: "Claude", outcome: .limits([
                limit("Weekly", 67, resetsIn: 7 * 3_600 + 54 * 60),
                limit("Fable", 100, resetsIn: 7 * 3_600 + 54 * 60),
            ])),
            .init(name: "Codex", outcome: .limits([limit("Weekly", 42, resetsIn: 2 * 86_400 + 18 * 3_600 + 60)])),
            .init(name: "Antigravity", outcome: .limits([limit("Gemini · 5-hour", 17, resetsIn: 3_600 + 54 * 60)])),
        ])
        #expect(output == """
            Claude
              Weekly            67%  resets Fri 6 Nov 21:00 (in 7h 54m)
              Fable            100%  resets Fri 6 Nov 21:00 (in 7h 54m)
            Codex
              Weekly            42%  resets Mon 9 Nov 07:07 (in 2d 18h)
            Antigravity
              Gemini · 5-hour   17%  resets Fri 6 Nov 15:00 (in 1h 54m)

            """)
    }

    @Test
    func `a limit without a reset time has no reset text and no trailing space`() {
        let output = text([.init(name: "Codex", outcome: .limits([limit("Weekly", 5, resetsIn: nil), limit("5-hour", 100, resetsIn: 60)]))])
        #expect(output == """
            Codex
              Weekly    5%
              5-hour  100%  resets Fri 6 Nov 13:07 (in 1m)

            """)
    }

    @Test
    func `a reset time that has passed says now`() {
        let output = text([.init(name: "Claude", outcome: .limits([limit("Weekly", 100, resetsIn: -60)]))])
        #expect(output == "Claude\n  Weekly  100%  resets Fri 6 Nov 13:05 (now)\n")
    }

    @Test
    func `a reset time is always shown with its date, also when it is a week or more away`() {
        let output = text([.init(name: "Claude", outcome: .limits([limit("Monthly", 1, resetsIn: 20 * 86_400)]))])
        #expect(output == "Claude\n  Monthly  1%  resets Thu 26 Nov 13:06 (in 20d 0h)\n")
    }

    @Test
    func `a provider that isn't set up says so, and one with an error says what to do`() {
        let output = text([
            .init(name: "Claude", outcome: .failed(.loginExpired("Token expired, open Claude Code to refresh."))),
            .init(name: "Codex", outcome: .notSetUp),
            .init(name: "Antigravity", outcome: .limits([])),
        ])
        #expect(output == """
            Claude
              Token expired, open Claude Code to refresh.
            Codex
              not set up
            Antigravity
              no limits reported

            """)
    }

    @Test(arguments: [
        (UsageError.rateLimited(retryAfter: 300), "Rate limited (HTTP 429). Try again in 5m."),
        (.rateLimited(retryAfter: nil), "Rate limited (HTTP 429). Try again later."),
        (.server(status: 503), "The server had a problem (HTTP 503). Try again later."),
        (.network, "Couldn't connect. Check your network."),
        (.http(status: 418), "Unexpected response (HTTP 418)."),
        (.invalidResponse, "Couldn't read the usage response."),
        (.keychainDenied, "Keychain access was denied. Run aiusage again and allow access."),
        (.keychainTimedOut, "Reading the Keychain took too long. Unlock the login keychain and try again."),
        (.keychainReadFailed(status: 36), "Couldn't read the Keychain (security exited with status 36). Unlock the login keychain and try again."),
        (.keychainToolFailed, "Couldn't run /usr/bin/security to read the Keychain."),
        (.notLoggedIn("No Codex login found. Run codex login first."), "No Codex login found. Run codex login first."),
        (.unsupported("Codex uses an API key."), "Codex uses an API key."),
    ])
    func `each error is one line that says what to do`(error: UsageError, expected: String) {
        #expect(Report.message(for: error, now: now) == expected)
        #expect(!expected.contains("\n"))
    }

    @Test
    func `the output is plain text, without escape codes`() {
        let output = text([
            .init(name: "Claude", outcome: .limits([limit("Weekly", 95, resetsIn: 60)])),
            .init(name: "Codex", outcome: .failed(.network)),
        ])
        #expect(!output.unicodeScalars.contains { $0.value == 0x1B })
    }

    @Test(arguments: [
        ([Report.Section(name: "Claude", outcome: .limits([]))], 0),
        ([.init(name: "Claude", outcome: .limits([])), .init(name: "Codex", outcome: .notSetUp)], 0),
        ([.init(name: "Codex", outcome: .notSetUp, isNamed: true)], 1),
        ([.init(name: "Claude", outcome: .limits([])), .init(name: "Codex", outcome: .failed(.network))], 1),
        ([.init(name: "Claude", outcome: .failed(.loginExpired("x")), isNamed: true)], 1),
        ([.init(name: "Claude", outcome: .limits([])), .init(name: "Antigravity", outcome: .failed(.notLoggedIn("x")))], 0),
        ([.init(name: "Antigravity", outcome: .failed(.notLoggedIn("x")), isNamed: true)], 1),
        ([.init(name: "Claude", outcome: .failed(.loginExpired("x")))], 1),
        ([.init(name: "Claude", outcome: .failed(.unsupported("x")))], 1),
        ([.init(name: "Claude", outcome: .failed(.keychainDenied))], 1),
    ] as [([Report.Section], Int32)])
    func `the exit status is 0 only when every provider shown worked, or wasn't named and isn't set up or logged in`(sections: [Report.Section], expected: Int32) {
        #expect(Report(sections: sections).exitStatus == expected)
    }
}
