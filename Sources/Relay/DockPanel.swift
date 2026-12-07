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
        // Built once to be measured: the layout has a fixed width and a height that
        // follows from its rows.
        let fitted = NSHostingController(rootView: LivePanelView(model: model, onOpen: {}))
            .sizeThatFits(in: NSSize(width: PanelView.width, height: 10_000))
        let size = NSSize(width: PanelView.width, height: fitted.height.rounded(.up))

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
                }))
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
/// control: click, drag along the Dock, and right-click for a menu.
final class SurfaceView: NSView {
    var menuProvider: (() -> NSMenu?)?
    var onClick: (() -> Void)?
    /// Called with the horizontal distance
    /// the pointer has travelled since the press, then once when the drag ends.
    var onDrag: ((CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?
    /// Called on press and on release, for feedback that starts with the press.
    var onPressChange: ((Bool) -> Void)?

    private var pressX: CGFloat?
    private var isDragging = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        // Screen coordinates, because the window moves under the pointer during a drag.
        pressX = NSEvent.mouseLocation.x
        onPressChange?(true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let onDrag, let pressX else { return }
        let distance = NSEvent.mouseLocation.x - pressX
        // A few points of slack, so a slightly unsteady click is still a click.
        if isDragging || abs(distance) > 4 {
            isDragging = true
            onDrag(distance)
        }
    }

    override func mouseUp(with event: NSEvent) {
        pressX = nil
        onPressChange?(false)
        if isDragging {
            isDragging = false
            onDragEnd?()
        } else if event.clickCount == 1, bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }
}
