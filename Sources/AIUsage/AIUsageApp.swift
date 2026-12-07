import AIUsageKit
import AppKit
import SwiftUI

@main
struct AIUsageApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            PanelView(store: appDelegate.store)
        } label: {
            MenuBarLabel(store: appDelegate.store)
        }
        .menuBarExtraStyle(.window)
        // The default, `.automatic`, acts as `.contentMinSize` for this scene: the window grows with its content
        // but never shrinks back, so the content ends up floating in the middle of a window that is too tall.
        .windowResizability(.contentSize)
        // The hidden main menu's Quit item would answer Cmd-Q while the panel is open, even when the footer with the
        // Quit button is hidden. Without it, Cmd-Q works only through that button's shortcut.
        .commands {
            CommandGroup(replacing: .appTermination) {}
        }
    }
}

/// Owns the store, so polling starts at launch rather than when the panel first opens.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = UsageStore(providers: [
        ClaudeProvider(),
        CodexProvider(version: AppDelegate.version),
        AntigravityProvider(),
    ])

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.notice("launched version=\(Self.version, privacy: .public)")
        store.start()
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
