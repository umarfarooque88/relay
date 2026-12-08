import AppKit

/// How Relay's panels come and go: each rises from the piece of the Dock it belongs to,
/// and returns to it.
@MainActor
final class RisingPanel {
    private static let gapAboveDock: CGFloat = 8
    private static let screenMargin: CGFloat = 8
    /// How far below its resting place the panel starts and ends, so it reads as coming
    /// from, and going back to, the piece beneath it.
    private static let travel: CGFloat = 10

    let panel: NSPanel
    private var size: NSSize
    /// Whether the panel takes the keyboard while it is open, for panels with fields in them.
    private let takesKeyboard: Bool
    /// The intended state; the window itself lags behind it while animating.
    private(set) var isOpen = false
    /// Called whenever the panel opens or starts to close.
    var onChange: ((Bool) -> Void)?

    init(panel: NSPanel, size: NSSize, takesKeyboard: Bool = false) {
        self.panel = panel
        self.size = size
        self.takesKeyboard = takesKeyboard

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Just under the Dock itself, above ordinary windows.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        // Present on every desktop, but not over full-screen apps (the Dock is hidden there too).
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    /// `anchor` is the frame on screen of the piece the panel belongs to, when it is known.
    func toggle(above anchor: NSRect?) {
        if isOpen {
            hide()
        } else {
            show(above: anchor)
        }
    }

    /// Opens just above the Dock, centred on its piece. Without a known position it is
    /// centred on the pointer when the pointer is on the Dock, otherwise on the screen.
    func show(above anchor: NSRect?) {
        let pointer = NSEvent.mouseLocation
        let reference = anchor.map { NSPoint(x: $0.midX, y: $0.midY) } ?? pointer
        let screen =
            NSScreen.screens.first { $0.frame.contains(reference) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }

        let pointerIsOnDock = pointer.y <= screen.visibleFrame.minY
        let centre = anchor?.midX ?? (pointerIsOnDock ? pointer.x : screen.frame.midX)
        let minX = screen.frame.minX + Self.screenMargin
        let maxX = screen.frame.maxX - Self.screenMargin - size.width
        // Clear of the Dock, and of the piece itself when it is waiting outside the Dock.
        let floor = max(screen.visibleFrame.minY, anchor?.maxY ?? 0)
        let restingFrame = NSRect(
            origin: NSPoint(
                x: min(max(centre - size.width / 2, minX), maxX).rounded(),
                y: floor + Self.gapAboveDock),
            size: size)

        isOpen = true
        onChange?(true)
        if !panel.isVisible {
            // Start from where a closing panel would have ended; a panel caught mid-close
            // simply turns round from wherever it is.
            panel.alphaValue = 0
            panel.setFrame(restingFrame.offsetBy(dx: 0, dy: Self.reducedMotion ? 0 : -Self.travel), display: true)
            panel.orderFrontRegardless()
        }
        if takesKeyboard { panel.makeKey() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(restingFrame, display: true)
        }
    }

    /// For a panel whose content changes height: grows or shrinks it from the top, so its
    /// foot stays where it is above the Dock.
    func resize(height: CGFloat) {
        guard abs(height - size.height) > 0.5 else { return }
        size.height = height
        guard isOpen, panel.isVisible else { return }
        var frame = panel.frame
        frame.size.height = height
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.reducedMotion ? 0 : 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
        }
    }

    func hide() {
        guard isOpen else { return }
        isOpen = false
        onChange?(false)
        // Leaves along the path it arrived by.
        let exit = panel.frame.offsetBy(dx: 0, dy: Self.reducedMotion ? 0 : -Self.travel)
        let duration = 0.18
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrame(exit, display: true)
        }
        // Taken off screen on a timer, so that closing never depends on the animation
        // reaching its end; a faded-out window left in place would still swallow clicks.
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.02) { [weak self] in
            // Reopened before the close finished: leave it on screen.
            guard let self, !self.isOpen else { return }
            self.panel.orderOut(nil)
        }
    }

    private static var reducedMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
