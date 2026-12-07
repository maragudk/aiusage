import AIUsageKit
import AppKit
import SwiftUI

/// Tells whether option was held when the window this view is in last opened, and `false` while it is closed.
///
/// A `.window` style `MenuBarExtra` gives its content no click event. Observed on macOS 27.2, its window is kept
/// between openings, so `onAppear` is no sign of an opening, but it becomes key each time it opens. So this reads the
/// modifier keys when the window becomes key, and `PanelOpening` keeps the first answer until the window is off
/// screen again.
struct OptionClickReader: NSViewRepresentable {
    @Binding var openedWithOption: Bool

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.openedWithOption = $openedWithOption
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.openedWithOption = $openedWithOption
    }

    final class ReaderView: NSView {
        var openedWithOption: Binding<Bool>?
        private var opening = PanelOpening()
        private var observers: [any NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers = []
            guard let window else {
                return
            }
            observers = [
                observe(NSWindow.didBecomeKeyNotification, of: window) { $0.becameKey(optionHeld: Self.isOptionHeld) },
                // A window that is merely covered, or on a sleeping display, is still visible, so it stays open.
                observe(NSWindow.didChangeOcclusionStateNotification, of: window) { $0.closeIfOffScreen() },
                observe(NSWindow.didResignKeyNotification, of: window) { $0.closeIfOffScreen() },
            ]
            // In case the window became key before this view was in it. The state changes later, because SwiftUI
            // may be updating its views right now.
            if window.isKeyWindow {
                let optionHeld = Self.isOptionHeld
                DispatchQueue.main.async { [weak self] in
                    self?.becameKey(optionHeld: optionHeld)
                }
            }
        }

        private func observe(
            _ name: NSNotification.Name, of window: NSWindow, handle: @escaping @MainActor (ReaderView) -> Void
        ) -> any NSObjectProtocol {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let self {
                        handle(self)
                    }
                }
            }
        }

        private static var isOptionHeld: Bool {
            NSEvent.modifierFlags.contains(.option)
        }

        private func becameKey(optionHeld: Bool) {
            opening.becameKey(optionHeld: optionHeld)
            publish()
        }

        private func closeIfOffScreen() {
            guard let window, !window.isVisible else {
                return
            }
            opening.closed()
            publish()
        }

        private func publish() {
            guard let openedWithOption, openedWithOption.wrappedValue != opening.withOption else {
                return
            }
            openedWithOption.wrappedValue = opening.withOption
        }
    }
}
