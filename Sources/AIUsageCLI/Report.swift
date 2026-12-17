import AIUsageKit
import Foundation

/// What the command prints: one section per provider, and the exit status that goes with it.
struct Report: Equatable {
    struct Section: Equatable {
        let name: String
        let outcome: Outcome
        /// Whether the provider was named on the command line, which makes "not set up" and "not logged in" errors.
        var isNamed = false

        var succeeded: Bool {
            switch outcome {
            case .limits: true
            case .notSetUp, .failed(.notLoggedIn): !isNamed
            case .failed: false
            }
        }
    }

    enum Outcome: Equatable {
        /// The provider isn't set up on this Mac: `UsageProvider.isAvailable` is false.
        case notSetUp
        case limits([UsageLimit])
        case failed(UsageError)
    }

    let sections: [Section]

    /// 0 when every provider shown worked, apart from unnamed providers that aren't set up or logged in, and 1
    /// otherwise.
    var exitStatus: Int32 {
        sections.allSatisfy(\.succeeded) ? 0 : 1
    }

    /// The text to print. Limit names and percentages line up across all sections, so the output reads as one table.
    func text(now: Date, timeZone: TimeZone = .current) -> String {
        let limits = sections.flatMap { section -> [UsageLimit] in
            if case .limits(let limits) = section.outcome {
                return limits
            }
            return []
        }
        let nameWidth = limits.map(\.name.count).max() ?? 0
        let percentWidth = limits.map { UsageFormat.percent($0.percentUsed).count }.max() ?? 0

        var lines: [String] = []
        for section in sections {
            lines.append(section.name)
            switch section.outcome {
            case .notSetUp:
                lines.append("  not set up")
            case .failed(let error):
                lines.append("  " + Self.message(for: error, now: now))
            case .limits(let limits) where limits.isEmpty:
                lines.append("  no limits reported")
            case .limits(let limits):
                for limit in limits {
                    let namePadding = String(repeating: " ", count: nameWidth - limit.name.count)
                    let percent = UsageFormat.percent(limit.percentUsed)
                    let percentPadding = String(repeating: " ", count: percentWidth - percent.count)
                    var line = "  \(limit.name)\(namePadding)  \(percentPadding)\(percent)"
                    if let resetsAt = limit.resetsAt {
                        line += "  resets \(Self.resetTime(resetsAt, timeZone: timeZone)) (\(UsageFormat.relative(to: resetsAt, now: now)))"
                    }
                    lines.append(line)
                }
            }
        }
        return lines.map { $0 + "\n" }.joined()
    }

    /// A reset time with its weekday, date and time, like "Fri 6 Nov 21:00", in English whatever the locale, so the
    /// output stays the same for whoever reads it.
    static func resetTime(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE d MMM HH:mm"
        return formatter.string(from: date)
    }

    /// One line that says what went wrong and what to do about it. Where `UsageError.message` promises to try again
    /// later, which a one-shot command doesn't, this says what to do instead.
    static func message(for error: UsageError, now: Date) -> String {
        switch error {
        case .rateLimited(let retryAfter):
            let when = retryAfter.map { UsageFormat.relative(to: now.addingTimeInterval($0), now: now) } ?? "later"
            return "Rate limited (HTTP 429). Try again \(when)."
        case .server(let status):
            return "The server had a problem (HTTP \(status)). Try again later."
        case .keychainDenied:
            return "Keychain access was denied. Run aiusage again and allow access."
        case .keychainTimedOut:
            return "Reading the Keychain took too long. Unlock the login keychain and try again."
        case .keychainReadFailed:
            return error.message + " Unlock the login keychain and try again."
        case .notLoggedIn, .loginExpired, .unsupported, .keychainToolFailed, .http, .network, .invalidResponse:
            return error.message
        }
    }
}
