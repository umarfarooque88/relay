import AppKit
import ClockKit
import MemoryKit
import SwiftUI

/// Relay's place on screen: the wide memory bar and, beside it, the clock. Dock tiles are
/// square and cannot host system glass, so both live in one borderless window a level above
/// the Dock, laid exactly over the slot of blank spacers: the bar across the first three,
/// the clock on the fourth, with the Dock's own gap between icons left between them.
@MainActor
final class BarOverlayController {
    /// How the Dock lays out a tile inside its item frame (measured at tile sizes 59 and 73):
    /// the item is 4 pt wider and 20 pt taller than the tile, with the tile 5 pt above the
    /// item's bottom edge and centred horizontally.
    private static let tileSidePadding: CGFloat = 2
    private static let tileBottomOffset: CGFloat = 5
    /// The macOS icon grid: artwork is 103/128 of the tile.
    private static let iconInset: CGFloat = 12.5 / 128
    /// Sizes and margins used when there is no slot to sit in.
    private static let looseSize = NSSize(width: 176, height: 48)
    private static let looseGap: CGFloat = 12
    private static let looseMargin: CGFloat = 16

    /// Where the two pieces go, in screen coordinates.
    private struct Layout: Equatable {
        var bar: NSRect
        /// Nil when the slot has no space for the clock.
        var clock: NSRect?
        /// Nil when the slot has no space for the checks.
        var checks: NSRect?

        var frame: NSRect { [clock, checks].compactMap { $0 }.reduce(bar) { $0.union($1) } }
    }

    private let panel: NSPanel
    private let barSurface = SurfaceView(frame: .zero)
    private let glass = NSGlassEffectView()
    private let content = BarContentView()
    private let clockSurface = SurfaceView(frame: .zero)
    private let clockGlass = NSGlassEffectView()
    private let clockView = ClockFaceView(frame: .zero)
    private let checksSurface = SurfaceView(frame: .zero)
    private let checksGlass = NSGlassEffectView()
    private let checksView = ChecksBarView(frame: .zero)
    private let model: MemoryModel
    private let clock: ClockModel
    private let checks: ChecksModel

    /// A click on the memory bar, on the clock, and on the checks.
    var onClick: (() -> Void)?
    var onClockClick: (() -> Void)?
    var onChecksClick: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?
    /// Called when the bar is dropped after a drag, with the x position of its centre.
    var onDrop: ((CGFloat) -> Void)?

    /// Where the pieces are while they are on screen.
    private var layout: Layout?
    private var dragStart: NSRect?
    /// Where they were last told to rest; a drag clears it so they are re-settled after.
    private var settled: Layout?
    private var missingSince: Date?
    private var isOnDock = false

    /// The memory bar's frame on screen, while it is showing.
    var barFrame: NSRect? { frame(of: barSurface) }
    /// The clock's frame on screen, while it is showing.
    var clockFrame: NSRect? { clockSurface.isHidden ? nil : frame(of: clockSurface) }
    /// The checks tile's frame on screen, while it is showing.
    var checksFrame: NSRect? { checksSurface.isHidden ? nil : frame(of: checksSurface) }

    private func frame(of surface: NSView) -> NSRect? {
        guard layout != nil else { return nil }
        return surface.frame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
    }

    init(model: MemoryModel, clock: ClockModel, checks: ChecksModel) {
        self.model = model
        self.clock = clock
        self.checks = checks
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.looseSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // One level above the Dock, so the bar sits on the Dock's glass rather than under it.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        // On every desktop; not in full-screen spaces, where the Dock is hidden.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        // System glass is only used away from the Dock. In the Dock the pieces sit directly on
        // the Dock's own Liquid Glass: a second glass layer stacked on it (regular or clear,
        // AppKit or SwiftUI - all were tried) renders as a flat grey slab.
        glass.style = .regular
        clockGlass.style = .regular
        checksGlass.style = .regular
        // On the Dock or off it, there is always glass behind the clock.
        clockView.isOnGlass = true

        barSurface.onClick = { [weak self] in self?.onClick?() }
        clockSurface.onClick = { [weak self] in self?.onClockClick?() }
        checksSurface.onClick = { [weak self] in self?.onChecksClick?() }
        let pieces: [(SurfaceView, NSGlassEffectView, NSView)] = [
            (barSurface, glass, content), (clockSurface, clockGlass, clockView),
            (checksSurface, checksGlass, checksView),
        ]
        let root = NSView(frame: panel.contentLayoutRect)
        for (surface, glass, content) in pieces {
            surface.menuProvider = { [weak self] in self?.menuProvider?() }
            // Feedback on press, not on release.
            surface.onPressChange = { [weak content] isPressed in
                content?.animator().alphaValue = isPressed ? 0.6 : 1
            }
            // Any piece drags them all: they are one item in the Dock.
            surface.onDrag = { [weak self] distance in self?.drag(by: distance) }
            surface.onDragEnd = { [weak self] in self?.endDrag() }
            for layer in [glass, content] {
                layer.frame = surface.bounds
                layer.autoresizingMask = [.width, .height]
                surface.addSubview(layer)
            }
            root.addSubview(surface)
        }
        panel.contentView = root

        refresh()
        model.onChange = { [weak self] in self?.refresh() }
        refreshClock()
        clock.onChange = { [weak self] in self?.refreshClock() }
        refreshChecks()
        checks.onChange = { [weak self] in self?.refreshChecks() }
    }

    /// Hands the newest state of the checks to their tile, which redraws itself if it shows.
    private func refreshChecks() {
        checksView.show(ChecksBarContent(model: checks), style: checks.style)
        updateChecksGlass()
    }

    /// Away from the Dock, a style with no ground of its own gets a pane of glass to sit on.
    private func updateChecksGlass() {
        checksGlass.isHidden = isOnDock || !checks.style.isClear
    }

    /// Hands the newest reading to the content view, which redraws itself.
    private func refresh() {
        content.snapshot = model.snapshot
        content.history = model.history
        content.needsDisplay = true
    }

    /// Hands the time and the user's choices to the clock, which redraws itself if they show.
    private func refreshClock() {
        let settings = clock.settings
        clockView.show(clock.face, reading: clock.reading, label: settings.label, uses24Hour: settings.uses24Hour)
        updateClockGlass()
    }

    /// Puts the pieces in their Dock slot. With no slot (no spacers yet, or no Accessibility
    /// access) they wait in the bottom-right corner so they are still visible and the menu
    /// can finish the setup. While the Dock itself is off screen they hide with it.
    func place(in slot: DockLocator.Slot) {
        guard dragStart == nil else { return }  // The pointer has it.
        let target: Layout?
        switch slot {
        case .found(let frames):
            missingSince = nil
            target = Self.slotLayout(covering: frames)
            setOnDock(true)
        case .missing:
            // Short gaps are normal while the Dock restarts or rebuilds its items;
            // stay put through them instead of jumping to the corner and back.
            let now = Date()
            let since = missingSince ?? now
            missingSince = since
            if layout != nil, now.timeIntervalSince(since) < 6 { return }
            target = Self.looseLayout()
            setOnDock(false)
        }
        guard let target else {
            if panel.isVisible { panel.orderOut(nil) }
            layout = nil
            settled = nil
            return
        }
        if target != settled {
            let frame = target.frame
            glass.cornerRadius = target.bar.height * BarContentView.cornerRadiusRatio
            clockGlass.cornerRadius = target.bar.height * BarContentView.cornerRadiusRatio
            checksGlass.cornerRadius = target.bar.height * BarContentView.cornerRadiusRatio
            if panel.isVisible, panel.frame.size == frame.size {
                // Glide to follow the Dock (or to settle after a drag) rather than jump.
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.3
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().setFrame(frame, display: true)
                }
            } else {
                panel.setFrame(frame, display: true)
            }
            barSurface.frame = target.bar.offsetBy(dx: -frame.minX, dy: -frame.minY)
            clockSurface.isHidden = target.clock == nil
            if let clock = target.clock {
                clockSurface.frame = clock.offsetBy(dx: -frame.minX, dy: -frame.minY)
            }
            checksSurface.isHidden = target.checks == nil
            if let checks = target.checks {
                checksSurface.frame = checks.offsetBy(dx: -frame.minX, dy: -frame.minY)
            }
            settled = target
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        layout = target
    }

    private func setOnDock(_ isOnDock: Bool) {
        guard self.isOnDock != isOnDock || glass.isHidden != isOnDock else { return }
        self.isOnDock = isOnDock
        glass.isHidden = isOnDock
        content.isOnDock = isOnDock
        content.needsDisplay = true
        checksView.isOnDock = isOnDock
        updateChecksGlass()
        updateClockGlass()
    }

    /// Away from the Dock, a face with no ground of its own gets a pane of glass to sit on.
    private func updateClockGlass() {
        clockGlass.isHidden = isOnDock || !clockView.face.isClear
    }

    // MARK: Dragging

    /// The pieces slide along the Dock with the pointer.
    private func drag(by distance: CGFloat) {
        let start = dragStart ?? panel.frame
        dragStart = start
        guard let screen = panel.screen ?? NSScreen.screens.first else { return }
        var moved = start
        moved.origin.x = min(max(start.minX + distance, screen.frame.minX), screen.frame.maxX - start.width)
        panel.setFrameOrigin(moved.origin)
        settled = nil
    }

    /// On release the slot is moved to the nearest gap in the Dock; `place` then settles
    /// the pieces into it (or back where they were, if nothing moved).
    private func endDrag() {
        dragStart = nil
        onDrop?(panel.frame.midX)
    }

    /// The bar across the first three spacers, the clock on the fourth and the checks across
    /// the last three, each the same height as the icons beside it and on the same line, so
    /// they read as two wide icons with an ordinary one between. Nil while the Dock is off
    /// screen (hidden).
    private static func slotLayout(covering spacers: [NSRect]) -> Layout? {
        guard spacers.count >= DockSlot.barSpacers, let first = spacers.first else { return nil }
        let tile = first.width - 2 * tileSidePadding
        let inset = tile * iconInset
        func piece(from left: NSRect, to right: NSRect) -> NSRect {
            NSRect(
                x: left.minX + tileSidePadding + inset,
                y: left.minY + tileBottomOffset + inset,
                width: right.maxX - left.minX - 2 * (tileSidePadding + inset),
                height: tile - 2 * inset)
        }
        // A slot made by an earlier Relay is shorter, and has no room for the later pieces.
        let clock = DockSlot.barSpacers
        let layout = Layout(
            bar: piece(from: first, to: spacers[clock - 1]),
            clock: spacers.count > clock ? piece(from: spacers[clock], to: spacers[clock]) : nil,
            checks: spacers.count >= DockSlot.spacerCount
                ? piece(from: spacers[clock + 1], to: spacers[DockSlot.spacerCount - 1]) : nil)
        guard layout.bar.height >= 24, NSScreen.screens.contains(where: { $0.frame.contains(layout.frame) })
        else { return nil }
        return layout
    }

    private static func looseLayout() -> Layout? {
        guard let screen = NSScreen.screens.first else { return nil }
        let checks = NSRect(
            x: screen.frame.maxX - looseMargin - looseSize.width, y: screen.frame.minY + looseMargin,
            width: looseSize.width, height: looseSize.height)
        let clock = NSRect(
            x: checks.minX - looseGap - looseSize.height, y: checks.minY, width: looseSize.height,
            height: looseSize.height)
        let bar = NSRect(
            x: clock.minX - looseGap - looseSize.width, y: clock.minY, width: looseSize.width,
            height: looseSize.height)
        return Layout(bar: bar, clock: clock, checks: checks)
    }
}

/// Bar content, in the manner of a system widget: a quiet caption, the reading as the one
/// prominent figure, and the running graph as a soft sparkline beneath them.
///
/// Drawn with Core Graphics rather than SwiftUI: this view repaints twice a second for as
/// long as the Mac is on, and the SwiftUI version spent about 5% of a core doing it.
final class BarContentView: NSView {
    /// The bar's corners match the icons beside it.
    static let cornerRadiusRatio = FaceCanvas.cornerRadiusRatio

    var snapshot: MemorySnapshot?
    var history = PressureHistory(capacity: 2)
    /// True while the bar sits in its Dock slot, on the Dock's own glass.
    var isOnDock = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // Designed at 48 pt tall (a 59 pt Dock tile); everything scales with the Dock.
        let unit = bounds.height / 48
        if isOnDock { Self.drawEdgeLight(in: context, bounds: bounds) }

        // The reading sits high in the bar and the graph is confined to the space beneath it,
        // so the two cannot meet even at 100% pressure.
        let figureFont = Self.rounded(ofSize: 16 * unit)
        let baseline = bounds.maxY - 6.5 * unit - figureFont.capHeight
        let sides = 11 * unit
        drawReading(left: bounds.minX + sides, right: bounds.maxX - sides, baseline: baseline, unit: unit)

        let bottom = bounds.minY + 5.5 * unit
        let graph = NSRect(
            x: bounds.minX + sides, y: bottom,
            width: bounds.width - 2 * sides, height: baseline - 3.5 * unit - bottom)
        Sparkline.draw(history, in: context, rect: graph, unit: unit)
    }

    /// On the Dock the bar has no fill of its own: the Dock's glass is the surface. Only the
    /// light an edge of glass would catch is drawn - a faint sheen and a bright rim.
    nonisolated static func drawEdgeLight(in context: CGContext, bounds: NSRect) {
        let shape = RoundedRectangle(cornerRadius: bounds.height * FaceCanvas.cornerRadiusRatio, style: .continuous)
            .path(in: bounds).cgPath
        let space = CGColorSpaceCreateDeviceRGB()
        let top = CGPoint(x: 0, y: bounds.maxY)
        let bottom = CGPoint(x: 0, y: bounds.minY)

        context.saveGState()
        context.addPath(shape)
        context.clip()
        if let sheen = CGGradient(
            colorSpace: space, colorComponents: [1, 1, 1, 0.09, 1, 1, 1, 0.02], locations: [0, 1], count: 2)
        {
            context.drawLinearGradient(sheen, start: top, end: bottom, options: [])
        }
        // Stroked at 2 pt and clipped to the shape, which leaves a 1 pt rim on the inside.
        context.addPath(shape)
        context.setLineWidth(2)
        context.replacePathWithStrokedPath()
        context.clip()
        if let rim = CGGradient(
            colorSpace: space, colorComponents: [1, 1, 1, 0.50, 1, 1, 1, 0.08, 1, 1, 1, 0.20],
            locations: [0, 0.5, 1], count: 3)
        {
            context.drawLinearGradient(rim, start: top, end: bottom, options: [])
        }
        context.restoreGState()
    }

    /// "Memory Pressure" on the left, the percentage on the right, on one baseline.
    private func drawReading(left: CGFloat, right: CGFloat, baseline: CGFloat, unit: CGFloat) {
        let captionFont = NSFont.systemFont(ofSize: 10.5 * unit, weight: .medium)
        let figureFont = Self.rounded(ofSize: 16 * unit)
        let signFont = Self.rounded(ofSize: 10.5 * unit)

        let figure = NSAttributedString(
            string: snapshot.map { "\(Int(($0.pressure * 100).rounded()))" } ?? "–",
            attributes: [.font: figureFont, .foregroundColor: NSColor.labelColor, .kern: -0.2 * unit])
        let sign = NSAttributedString(
            string: "%", attributes: [.font: signFont, .foregroundColor: NSColor.secondaryLabelColor])
        let caption = NSAttributedString(
            string: "Memory Pressure",
            attributes: [.font: captionFont, .foregroundColor: NSColor.secondaryLabelColor])

        // Text is positioned by the bottom of its line box, which lies a descender below the baseline.
        let signX = right - sign.size().width
        sign.draw(at: NSPoint(x: signX, y: baseline + signFont.descender))
        figure.draw(at: NSPoint(x: signX - 0.5 * unit - figure.size().width, y: baseline + figureFont.descender))
        caption.draw(at: NSPoint(x: left, y: baseline + captionFont.descender))
    }

    static func rounded(ofSize size: CGFloat) -> NSFont {
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityLabel() -> String? { "Memory pressure" }
    override func accessibilityValue() -> Any? {
        snapshot.map { "\(Int(($0.pressure * 100).rounded())) percent" } ?? "unavailable"
    }
}
