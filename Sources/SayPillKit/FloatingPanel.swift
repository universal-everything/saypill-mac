import AppKit

extension NSPanel {
    /// A window without a frame that floats above everything, on all desktops and next to apps in full screen. It never takes the keyboard.
    static func floating(level: NSWindow.Level = .statusBar) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.becomesKeyOnlyIfNeeded = true; panel.isReleasedWhenClosed = false
        return panel
    }
    /// The same window, made anew. Call it each time before a hidden one is shown: macOS can leave a hidden window on a single desktop, and then it opens where nobody sees it.
    /// Nothing brings such a window back to the other desktops, not even setting `collectionBehavior` again (macOS 27.3).
    func renewed() -> NSPanel {
        let new = NSPanel.floating(level: level), content = contentView
        new.ignoresMouseEvents = ignoresMouseEvents
        contentView = nil; new.setFrame(frame, display: false); new.contentView = content
        orderOut(nil); close()
        return new
    }
}
