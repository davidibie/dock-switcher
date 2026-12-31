import AppKit

/// A normal-level, nonactivating editor. The menu-bar-only application is
/// an accessory app and has no app menu; activating it on a Space can leave
/// the system menu bar without an active menu. This panel accepts editing
/// input without activating its owner, and remains on the Space where opened.
@MainActor
public final class ProfileEditorPanel: NSPanel {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public static func centerOrigin(windowSize: NSSize, visibleFrame: NSRect) -> NSPoint {
        NSPoint(x: visibleFrame.midX - windowSize.width / 2, y: visibleFrame.midY - windowSize.height / 2)
    }

    public init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 740, height: 615),
                   styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        title = "Dock Switcher — Profiles"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = false
        becomesKeyOnlyIfNeeded = false
        level = .normal
        collectionBehavior = [.managed, .fullScreenNone]
        minSize = NSSize(width: 680, height: 565)
    }
}
