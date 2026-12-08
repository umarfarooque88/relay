import AppKit
import SwiftUI

/// The full readout: a Liquid Glass panel that rises from the Dock bar when the bar is
/// clicked, and goes away on a click anywhere else, as a menu would. It comes and goes
/// exactly as the clock's panel and the checks' panel do.
@MainActor
final class DetailPanelController: NSObject, NSWindowDelegate {
    private static let cornerRadius: CGFloat = 26

    private let rising: RisingPanel

    init(model: MemoryModel) {
        // The height is the content's own: it is told to the panel as soon as it is laid
        // out, and again when the readout gives way to the gallery of styles.
        let size = NSSize(width: PanelView.width, height: 340)

        let panel = KeyPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        rising = RisingPanel(panel: panel, size: size, takesKeyboard: true)
        super.init()

        let rising = rising
        let hosting = NSHostingView(
            rootView: LivePanelView(
                model: model,
                onOpen: { [weak rising] in
                    ActivityMonitor.open()
                    rising?.hide()
                },
                onHeight: { [weak rising] in rising?.resize(height: $0) }))
        hosting.sizingOptions = []

        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = Self.cornerRadius
        glass.contentView = hosting

        let root = NSView(frame: panel.contentLayoutRect)
        glass.frame = root.bounds
        glass.autoresizingMask = [.width, .height]
        root.addSubview(glass)
        panel.contentView = root
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide() }
    }

    /// `anchor` is the bar's frame on screen, when it is known.
    func toggle(above anchor: NSRect?) {
        rising.toggle(above: anchor)
    }

    func hide() {
        rising.hide()
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}

enum ActivityMonitor {
    @MainActor static func open() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// The pieces in the Dock only display information, so the whole surface of each is one
/// control: click, and right-click for a menu. They do not drag: moving them means moving
/// the spacers beneath, which the Dock only does by restarting, and a restart is too much
/// to hang on a slip of the pointer. Like Finder and the Trash, they stay where they are.
///
/// A double-click lifts a piece out of the Dock to stand on the screen as a widget, and a
/// double-click on the widget sends it back. Out there it is in a window of its own, and
/// that window can be dragged about by the piece.
final class SurfaceView: NSView {
    var menuProvider: (() -> NSMenu?)?
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    /// Called on press and on release, for feedback that starts with the press.
    var onPressChange: ((Bool) -> Void)?
    /// Set while the piece is a widget: a drag moves its window, and a drag on its
    /// right-hand edge resizes it.
    var dragsWindow = false {
        didSet { window?.invalidateCursorRects(for: self) }
    }

    private var pressed: NSEvent?
    /// A click that is waiting to see whether it is the first half of a double-click.
    private var pendingClick: DispatchWorkItem?
    /// How long a click waits for a second one: the user's own double-click speed, but
    /// never so long that a plain click feels slow.
    private static var clickDelay: TimeInterval { min(NSEvent.doubleClickInterval, 0.26) }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Resizing a widget

    /// The strip down a widget's right-hand side that resizes it. A borderless window has
    /// no edge of its own to take hold of.
    private var grip: NSRect {
        let width = min(14, bounds.width / 4)
        return NSRect(x: bounds.maxX - width, y: bounds.minY, width: width, height: bounds.height)
    }

    /// The window's frame and the pointer's place when a resize began.
    private var resizing: (frame: NSRect, pointer: CGFloat)?

    override func resetCursorRects() {
        if dragsWindow { addCursorRect(grip, cursor: .frameResize(position: .right, directions: .all)) }
    }

    /// Grows or shrinks the window with the pointer, in proportion, about its top-left corner.
    private func resize(to pointer: CGFloat) {
        guard let window, let resizing else { return }
        let ratio = resizing.frame.width / resizing.frame.height
        let width = min(max(resizing.frame.width + pointer - resizing.pointer, window.contentMinSize.width), window.contentMaxSize.width)
        let height = width / ratio
        window.setFrame(
            NSRect(x: resizing.frame.minX, y: resizing.frame.maxY - height, width: width, height: height), display: true)
        window.invalidateCursorRects(for: self)
    }

    /// A press that is waiting to be shown.
    private var pendingPress: DispatchWorkItem?

    /// Shows the piece as pressed, or no longer. Where a double-click means something, a
    /// press is shown only once it has been held a moment: the two quick clicks of a
    /// double-click then leave the piece as it was, with no flicker before it moves.
    private func showPress(_ isPressed: Bool) {
        pendingPress?.cancel()
        pendingPress = nil
        guard isPressed, onDoubleClick != nil else {
            onPressChange?(isPressed)
            return
        }
        let press = DispatchWorkItem { [weak self] in
            self?.pendingPress = nil
            self?.onPressChange?(true)
        }
        pendingPress = press
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: press)
    }

    override func mouseDown(with event: NSEvent) {
        if dragsWindow, let window, grip.contains(convert(event.locationInWindow, from: nil)) {
            resizing = (window.frame, NSEvent.mouseLocation.x)
            return
        }
        if event.clickCount == 2 {
            // The second click of two: the first must not also count as a click.
            pendingClick?.cancel()
            pendingClick = nil
            pressed = nil
            showPress(false)
            onDoubleClick?()
        } else {
            pressed = event
            showPress(true)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if resizing != nil { return resize(to: NSEvent.mouseLocation.x) }
        guard dragsWindow, let pressed else { return }
        // The window takes the drag from here, and no click follows it.
        self.pressed = nil
        showPress(false)
        window?.performDrag(with: pressed)
    }

    /// A press that ends on the piece is a click, however the pointer wandered meanwhile.
    override func mouseUp(with event: NSEvent) {
        if resizing != nil {
            resizing = nil
            return
        }
        guard pressed != nil else { return }
        pressed = nil
        showPress(false)
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        // With nothing to do on a double-click there is nothing to wait for.
        guard onDoubleClick != nil else {
            onClick?()
            return
        }
        let click = DispatchWorkItem { [weak self] in
            self?.pendingClick = nil
            self?.onClick?()
        }
        pendingClick = click
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.clickDelay, execute: click)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }
}
