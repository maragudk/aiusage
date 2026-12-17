import AIUsageKit

/// Fetches the selected providers once each, at the same time, and reports on each.
enum UsageCheck {
    /// - Parameters:
    ///   - providers: every provider, in the order to show them.
    ///   - named: the IDs of the providers named on the command line, or none for every provider.
    static func run(providers: [any UsageProvider], named: [String]) async -> Report {
        let selected = named.isEmpty ? providers : providers.filter { named.contains($0.id) }
        let outcomes = await withTaskGroup(of: (Int, Report.Outcome).self) { group in
            for (index, provider) in selected.enumerated() {
                // The outcome comes from a function rather than from `do`/`catch` in this closure: Swift 6.4.2 in
                // release builds mixed up the results of a closure that returned a tuple from both branches.
                group.addTask { (index, await outcome(of: provider)) }
            }
            var outcomes: [(Int, Report.Outcome)] = []
            for await outcome in group {
                outcomes.append(outcome)
            }
            return outcomes.sorted { $0.0 < $1.0 }
        }
        return Report(sections: outcomes.map { index, outcome in
            Report.Section(name: selected[index].name, outcome: outcome, isNamed: !named.isEmpty)
        })
    }

    private static func outcome(of provider: any UsageProvider) async -> Report.Outcome {
        guard provider.isAvailable else {
            return .notSetUp
        }
        do throws(UsageError) {
            return .limits(try await provider.fetchLimitsRefreshingLogin())
        } catch {
            return .failed(error)
        }
    }
}
