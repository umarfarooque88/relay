import AppKit
import SwiftUI

/// The full readout: a Liquid Glass panel that rises from the Dock bar when the bar is
/// clicked, and returns to it when the bar is clicked again.
@MainActor
final class DetailPanelController {
    private static let cornerRadius: CGFloat = 26

    private let rising: RisingPanel

    init(model: MemoryModel) {
        let content = LivePanelView(model: model)
        // The layout has a fixed width and a height that follows from its rows.
        let fitted = NSHostingController(rootView: content)
            .sizeThatFits(in: NSSize(width: PanelView.width, height: 10_000))
        let size = NSSize(width: PanelView.width, height: fitted.height.rounded(.up))

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        rising = RisingPanel(panel: panel, size: size)

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []

        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = Self.cornerRadius
        glass.contentView = hosting

        let root = SurfaceView(frame: panel.contentLayoutRect)
        root.isDraggable = true
        root.menuProvider = { [weak self] in self?.makeMenu() }
        root.onDoubleClick = { ActivityMonitor.open() }
        glass.frame = root.bounds
        glass.autoresizingMask = [.width, .height]
        root.addSubview(glass)
        panel.contentView = root
    }

    /// `anchor` is the bar's frame on screen, when it is known.
    func toggle(above anchor: NSRect?) {
        rising.toggle(above: anchor)
    }

    @objc func hide() {
        rising.hide()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Activity Monitor", action: #selector(openActivityMonitor), keyEquivalent: "")
        menu.addItem(withTitle: "Hide", action: #selector(hide), keyEquivalent: "")
        for item in menu.items { item.target = self }
        return menu
    }

    @objc private func openActivityMonitor() {
        ActivityMonitor.open()
    }
}

enum ActivityMonitor {
    @MainActor static func open() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// The glass surfaces only display information, so the whole surface is one control:
/// click (or drag, where allowed), double-click, and right-click for a menu.
final class SurfaceView: NSView {
    var menuProvider: (() -> NSMenu?)?
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    /// Lets the window be dragged freely by its surface.
    var isDraggable = false
    /// For surfaces that manage their own dragging: called with the horizontal distance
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
        if event.clickCount == 2, let onDoubleClick {
            onDoubleClick()
        } else if isDraggable {
            window?.performDrag(with: event)
        } else {
            // Screen coordinates, because the window moves under the pointer during a drag.
            pressX = NSEvent.mouseLocation.x
            onPressChange?(true)
        }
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
