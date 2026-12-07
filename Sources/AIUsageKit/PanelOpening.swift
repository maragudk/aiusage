/// Whether the menu bar panel was opened with option held, decided once per opening.
///
/// The panel's window can become key more than once while it is open, for example when the user switches to
/// another app and then clicks back into the panel. Only the first time counts, so pressing or releasing option
/// while the panel is open changes nothing.
public struct PanelOpening {
    /// Whether option was held when the panel opened. `false` while it is closed.
    public private(set) var withOption = false
    private var isOpen = false

    public init() {}

    /// The panel's window became key, with option held or not. Opens the panel if it was closed.
    public mutating func becameKey(optionHeld: Bool) {
        guard !isOpen else {
            return
        }
        isOpen = true
        withOption = optionHeld
    }

    /// The panel's window went off screen.
    public mutating func closed() {
        isOpen = false
        withOption = false
    }
}
