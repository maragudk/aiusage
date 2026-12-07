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
    /// same for the window to fit the content exactly. That holds with and without the footer.
    @Test(arguments: [false, true])
    func `the panel has one height, however much room it is offered`(openedWithOption: Bool) async {
        // Long enough to wrap at the panel's width. Wrapping text can otherwise be squeezed onto fewer lines.
        let name = String(repeating: "A long limit name ", count: 6)
        let store = await Self.store(limitName: name)

        let controller = NSHostingController(rootView: PanelView(store: store, openedWithOption: openedWithOption))
        let shortest = controller.sizeThatFits(in: CGSize(width: 300, height: 0))
        let tallest = controller.sizeThatFits(in: CGSize(width: 300, height: 10_000))

        #expect(shortest.width == 300)
        #expect(tallest.width == 300)
        #expect(shortest.height == tallest.height)
    }

    @Test(arguments: [
        (openedWithOption: false, hasSections: true, shows: false),
        (openedWithOption: true, hasSections: true, shows: true),
        (openedWithOption: false, hasSections: false, shows: true),
        (openedWithOption: true, hasSections: false, shows: true),
    ])
    func `the footer shows on option-click, or when there is no section to show`(
        openedWithOption: Bool, hasSections: Bool, shows: Bool
    ) {
        #expect(PanelView.showsFooter(openedWithOption: openedWithOption, hasSections: hasSections) == shows)
    }

    /// Without option, the panel is the section and its padding, with no divider or footer after it.
    @Test
    func `a normal click shows only the sections`() async throws {
        let store = await Self.store(limitName: "Weekly")
        let section = try #require(store.visibleSections.first)
        let sectionOnly = ProviderSectionView(section: section, now: .now) {}
            .padding(14)
            .frame(width: 300)
            .fixedSize(horizontal: false, vertical: true)

        let panel = Self.height(of: PanelView(store: store))
        let withFooter = Self.height(of: PanelView(store: store, openedWithOption: true))

        #expect(panel == Self.height(of: sectionOnly))
        #expect(withFooter > panel)
    }

    /// With nothing else to show, the footer is there on a normal click too, so the app can always be quit.
    @Test
    func `the panel without sections shows the footer on a normal click`() {
        let store = UsageStore(providers: [])

        let panel = Self.height(of: PanelView(store: store))
        let withOption = Self.height(of: PanelView(store: store, openedWithOption: true))

        #expect(panel == withOption)
        // More than the padding alone.
        #expect(panel > 28)
    }

    private static func store(limitName: String) async -> UsageStore {
        let limit = UsageLimit(name: limitName, percentUsed: 50, resetsAt: nil, severity: nil)
        let store = UsageStore(providers: [FixedProvider(limits: [limit])])
        await store.refresh(.poll)
        return store
    }

    private static func height(of view: some View) -> CGFloat {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: 300, height: 10_000)).height
    }
}
