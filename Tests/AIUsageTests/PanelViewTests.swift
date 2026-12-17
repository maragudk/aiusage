import AppKit
import SwiftUI
import Testing

@testable import AIUsage
@testable import AIUsageKit

/// A provider that always answers with the same limits.
private struct FixedProvider: UsageProvider {
    var id = "claude"
    var name = "Claude"
    let loginRepair: LoginRepair? = nil
    let loginRefresh: LoginRefresh? = nil
    let isAvailable = true
    let limits: [UsageLimit]

    func fetchLimits() async throws(UsageError) -> [UsageLimit] {
        limits
    }
}

@MainActor
struct PanelViewTests {
    /// The panel's window is as tall as its content's smallest and largest heights allow, so the two must be the
    /// same for the window to fit the content exactly. That holds with and without the footer.
    @Test(arguments: [false, true])
    func `the panel has one height, however much room it is offered`(openedWithOption: Bool) async {
        // Long enough to wrap at the panel's width. Wrapping text can otherwise be squeezed onto fewer lines.
        let name = String(repeating: "A long limit name ", count: 6)
        let store = await Self.store(limitNames: [name])

        for controller in [
            NSHostingController(rootView: AnyView(PanelContent(store: store, openedWithOption: openedWithOption))),
            NSHostingController(rootView: AnyView(PanelView(store: store))),
        ] {
            let shortest = controller.sizeThatFits(in: CGSize(width: 300, height: 0))
            let tallest = controller.sizeThatFits(in: CGSize(width: 300, height: 10_000))

            #expect(shortest.width == 300)
            #expect(tallest.width == 300)
            #expect(shortest.height == tallest.height)
        }
    }

    @Test
    func `a normal click shows the sections with a divider between them, and nothing after`() async throws {
        let store = await Self.store(limitNames: ["Weekly", "5-hour"])
        let (first, second) = try Self.twoSections(of: store)

        let expected = Self.panel {
            first
            Divider()
            second
        }

        #expect(Self.height(of: PanelContent(store: store, openedWithOption: false)) == Self.height(of: expected))
        #expect(Self.height(of: PanelView(store: store)) == Self.height(of: expected))
    }

    @Test
    func `an option-click adds a divider and the footer after the last section`() async throws {
        let store = await Self.store(limitNames: ["Weekly", "5-hour"])
        let (first, second) = try Self.twoSections(of: store)

        let expected = Self.panel {
            first
            Divider()
            second
            Divider()
            Self.footer(of: store)
        }

        #expect(Self.height(of: PanelContent(store: store, openedWithOption: true)) == Self.height(of: expected))
    }

    /// With nothing else to show, the footer is there on a normal click too, so the app can always be quit.
    @Test(arguments: [false, true])
    func `the panel without sections shows only the footer`(openedWithOption: Bool) {
        let store = UsageStore(providers: [])

        let expected = Self.panel {
            Self.footer(of: store)
        }

        #expect(Self.height(of: PanelContent(store: store, openedWithOption: openedWithOption)) == Self.height(of: expected))
    }

    /// A store with one section per limit name, each with that one limit.
    private static func store(limitNames: [String]) async -> UsageStore {
        let providers = limitNames.enumerated().map { index, name in
            FixedProvider(
                id: "provider\(index)",
                name: "Provider \(index)",
                limits: [UsageLimit(name: name, percentUsed: 50, resetsAt: nil, severity: nil)]
            )
        }
        let store = UsageStore(providers: providers)
        await store.refresh(.poll)
        return store
    }

    private static func twoSections(of store: UsageStore) throws -> (ProviderSectionView, ProviderSectionView) {
        let sections = store.visibleSections
        try #require(sections.count == 2)
        return (
            ProviderSectionView(section: sections[0], now: .now) {},
            ProviderSectionView(section: sections[1], now: .now) {}
        )
    }

    private static func footer(of store: UsageStore) -> FooterView {
        FooterView(lastUpdated: store.lastUpdated, isRefreshing: store.isRefreshing, now: .now)
    }

    /// The given views laid out as the panel lays out its own.
    private static func panel(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(14)
            .frame(width: 300)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func height(of view: some View) -> CGFloat {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: 300, height: 10_000)).height
    }
}
