import SwiftUI

/// The panel that opens from the menu bar icon.
struct PanelView: View {
    let store: UsageStore
    /// Whether option was held when the panel opened. `OptionClickReader` sets it on each opening.
    @State private var openedWithOption: Bool

    init(store: UsageStore, openedWithOption: Bool = false) {
        self.store = store
        _openedWithOption = State(initialValue: openedWithOption)
    }

    /// The footer, with Launch at login and Quit, shows on option-click. With no section to show it shows anyway, so
    /// the panel is never empty and the app can always be quit.
    static func showsFooter(openedWithOption: Bool, hasSections: Bool) -> Bool {
        openedWithOption || !hasSections
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let sections = store.visibleSections
            VStack(alignment: .leading, spacing: 12) {
                ForEach(sections) { section in
                    if section.id != sections.first?.id {
                        Divider()
                    }
                    ProviderSectionView(section: section, now: context.date) {
                        store.repairLogin(for: section.id)
                    }
                }
                if Self.showsFooter(openedWithOption: openedWithOption, hasSections: !sections.isEmpty) {
                    if !sections.isEmpty {
                        Divider()
                    }
                    FooterView(
                        lastUpdated: store.lastUpdated,
                        isRefreshing: store.isRefreshing,
                        now: context.date
                    )
                }
            }
            .padding(14)
            .frame(width: 300)
            // One height whatever room is offered, so wrapping text is never squeezed onto fewer lines.
            .fixedSize(horizontal: false, vertical: true)
            .background(PanelWindowAnchor())
            .background(OptionClickReader(isOptionHeld: $openedWithOption))
        }
    }
}
