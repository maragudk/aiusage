import AppKit
import SwiftUI

/// Tells whether option was held when the panel opened.
///
/// A `.window` style `MenuBarExtra` gives its content no click event, and its window lives on between openings, so
/// `onAppear` is no sign of an opening. The window does become key each time it opens, which `PanelWindowAnchor`
/// relies on too, so this reads the modifier keys then. That happens once per opening, so pressing or releasing option
/// while the panel is open changes nothing.
///
/// Once the window is off screen, the value goes back to `false`. A normal click, the common case, then opens the
/// panel at its final height, instead of with the last option-click's footer that it has to drop.
struct OptionClickReader: NSViewRepresentable {
    @Binding var isOptionHeld: Bool

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isOptionHeld = $isOptionHeld
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.isOptionHeld = $isOptionHeld
    }

    final class ReaderView: NSView {
        var isOptionHeld: Binding<Bool>?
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
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) {
                    [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.set(NSEvent.modifierFlags.contains(.option))
                    }
                },
                center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) {
                    [weak self] _ in
                    MainActor.assumeIsolated {
                        // A key window is still open, even if hidden, for example by a sleeping display.
                        guard let window = self?.window, !window.occlusionState.contains(.visible), !window.isKeyWindow
                        else {
                            return
                        }
                        self?.set(false)
                    }
                },
            ]
            // In case the window became key before this view was in it. Later, because SwiftUI may be updating views
            // right now, and state mustn't change during an update.
            if window.isKeyWindow {
                let isOption = NSEvent.modifierFlags.contains(.option)
                DispatchQueue.main.async { [weak self] in
                    self?.set(isOption)
                }
            }
        }

        private func set(_ value: Bool) {
            guard let isOptionHeld, isOptionHeld.wrappedValue != value else {
                return
            }
            isOptionHeld.wrappedValue = value
        }
    }
}
