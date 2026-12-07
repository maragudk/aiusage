import SwiftUI

/// The panel that opens from the menu bar icon.
struct PanelView: View {
    let store: UsageStore
    @State private var openedWithOption = false

    var body: some View {
        PanelContent(store: store, openedWithOption: openedWithOption)
            .background(PanelWindowAnchor())
            .background(OptionClickReader(openedWithOption: $openedWithOption))
    }
}

/// The provider sections, and the footer if the panel was opened with option held.
///
/// The footer also shows when there is no section to show, so the panel is never empty and the app can always be
/// quit.
struct PanelContent: View {
    let store: UsageStore
    let openedWithOption: Bool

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
                if openedWithOption || sections.isEmpty {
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
        }
    }
}
