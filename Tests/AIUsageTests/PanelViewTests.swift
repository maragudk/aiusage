import AppKit
import SwiftUI
import Testing

@testable import AIUsage
@testable import AIUsageKit

/// A provider that always answers with the same limits.
private struct FixedProvider: UsageProvider {
    let id = "claude"
    let name = "Claude"
    let loginRepair: LoginRepair? = nil
    let isAvailable = true
    let limits: [UsageLimit]

    func fetchLimits() async throws(UsageError) -> [UsageLimit] {
        limits
    }
}

@MainActor
struct PanelViewTests {
    /// The panel's window is as tall as its content's smallest and largest heights allow, so the two must be the
    /// same for the window to fit the content exactly.
    @Test
    func `the panel has one height, however much room it is offered`() async {
        // Long enough to wrap at the panel's width. Wrapping text can otherwise be squeezed onto fewer lines.
        let name = String(repeating: "A long limit name ", count: 6)
        let limit = UsageLimit(name: name, percentUsed: 50, resetsAt: nil, severity: nil)
        let store = UsageStore(providers: [FixedProvider(limits: [limit])])
        await store.refresh(.poll)

        let controller = NSHostingController(rootView: PanelView(store: store))
        let shortest = controller.sizeThatFits(in: CGSize(width: 300, height: 0))
        let tallest = controller.sizeThatFits(in: CGSize(width: 300, height: 10_000))

        #expect(shortest.width == 300)
        #expect(tallest.width == 300)
        #expect(shortest.height == tallest.height)
    }
}
