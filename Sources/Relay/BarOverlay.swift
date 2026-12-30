import AppKit
import ClockKit
import MemoryKit
import SwiftUI
import WatchdogKit

/// Relay's place on screen: the wide memory bar, its twin for the processor, and the clock. Dock tiles are
/// square and cannot host system glass, so both live in one borderless window a level above
/// the Dock, laid exactly over the slot of blank spacers: the bar across the first three,
/// its twin across the next three, then the clock, with the Dock's own gap between icons left between them.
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
        /// Nil when the slot has no space for the processor.
        var cpu: NSRect?
        /// Nil when the slot has no space for the clock.
        var clock: NSRect?
        /// Nil when the slot has no space for the checks.
        var checks: NSRect?
        /// Nil when the slot has no space for Watchdog.
        var watchdog: NSRect?

        var frame: NSRect { [cpu, clock, checks, watchdog].compactMap { $0 }.reduce(bar) { $0.union($1) } }
    }

    private let panel: NSPanel
    private let barSurface = SurfaceView(frame: .zero)
    private let glass = NSGlassEffectView()
    private let content = BarContentView()
    private let cpuSurface = SurfaceView(frame: .zero)
    private let cpuGlass = NSGlassEffectView()
    private let cpuContent = BarContentView()
    private let clockSurface = SurfaceView(frame: .zero)
    private let clockGlass = NSGlassEffectView()
    private let clockView = ClockFaceView(frame: .zero)
    private let checksSurface = SurfaceView(frame: .zero)
    private let checksGlass = NSGlassEffectView()
    private let checksView = ChecksBarView(frame: .zero)
    /// Watchdog's tile only ever sits in the Dock (or the corner); it is not a widget.
    private let watchdogSurface = SurfaceView(frame: .zero)
    private let model: MemoryModel
    private let clock: ClockModel
    private let checks: ChecksModel

    /// A click on the memory or processor bar, on the clock, and on the checks.
    var onClick: (() -> Void)?
    var onCPUClick: (() -> Void)?
    var onClockClick: (() -> Void)?
    var onChecksClick: (() -> Void)?
    var onWatchdogClick: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?

    /// Where the pieces are while they are on screen.
    private var layout: Layout?
    /// Where they were last told to rest.
    private var settled: Layout?
    /// The stretch of the Dock all the pieces cover between them, while they are in it.
    var slotFrame: NSRect? { isOnDock ? layout?.frame : nil }
    private var missingSince: Date?
    private var isOnDock = false

    /// Where each piece is on screen, while it is showing: in the Dock, or out as a widget.
    var barFrame: NSRect? { frame(of: .bar) }
    var cpuFrame: NSRect? { frame(of: .cpu) }
    var clockFrame: NSRect? { frame(of: .clock) }
    var checksFrame: NSRect? { frame(of: .checks) }
    var watchdogFrame: NSRect? {
        guard !watchdogSurface.isHidden, let window = watchdogSurface.window, window.isVisible else { return nil }
        return window.convertToScreen(watchdogSurface.convert(watchdogSurface.bounds, to: nil))
    }

    private func frame(of piece: Piece) -> NSRect? {
        if let widget = widgets[piece] { return widget.isVisible ? widget.frame : nil }
        let surface = surface(for: piece)
        guard !surface.isHidden, let window = surface.window, window.isVisible else { return nil }
        return window.convertToScreen(surface.convert(surface.bounds, to: nil))
    }

    // MARK: Widgets

    /// The four pieces, any of which can leave the Dock to stand on the screen.
    enum Piece: String, CaseIterable {
        case bar, cpu, clock, checks
    }

    /// The windows of the pieces that are out of the Dock.
    private var widgets: [Piece: NSPanel] = [:]
    private var widgetObservers: [Piece: [NSObjectProtocol]] = [:]
    private var root = NSView()

    private func surface(for piece: Piece) -> SurfaceView {
        switch piece {
        case .bar: barSurface
        case .cpu: cpuSurface
        case .clock: clockSurface
        case .checks: checksSurface
        }
    }

    private func glass(for piece: Piece) -> NSGlassEffectView {
        switch piece {
        case .bar: glass
        case .cpu: cpuGlass
        case .clock: clockGlass
        case .checks: checksGlass
        }
    }

    private static func widgetKey(_ piece: Piece) -> String { "widget.\(piece.rawValue)" }

    /// A widget is a square, the size of the small widgets macOS puts on the desktop, and
    /// can be made anything from a good deal smaller to about twice that.
    private static let widgetSide: CGFloat = 170
    private static let widgetSides: ClosedRange<CGFloat> = 120...380
    /// A widget's corners, as a share of its side: a desktop widget's, except for the
    /// clock, whose faces are drawn with an icon's corners and must match them.
    private static func corner(of piece: Piece) -> CGFloat {
        piece == .clock ? FaceCanvas.cornerRadiusRatio : 0.135
    }

    /// Does what a double-click on the named piece does: "bar", "cpu", "clock" or "checks". For
    /// `--toggle-widget`, which is how the journey out and back is recorded and timed.
    func toggleWidget(named name: String) {
        Piece(rawValue: name).map(toggleWidget)
    }

    /// A double-click: out of the Dock if the piece is in it, and back if it is out.
    private func toggleWidget(_ piece: Piece) {
        // One journey at a time: a double-click while it is still travelling is ignored.
        guard !travelling.contains(piece) else { return }
        if widgets[piece] == nil {
            guard let start = frame(of: piece) else { return }
            // It lifts straight up from where it was and opens out into a square.
            let side = Self.widgetSide
            popOut(piece, to: NSRect(x: start.midX - side / 2, y: start.maxY + 40, width: side, height: side), from: start)
        } else {
            sendBack(piece)
        }
        onWidgetChange?()
    }

    /// The pieces on their way out of the Dock or back to it.
    private var travelling: Set<Piece> = []
    /// Over the Dock, so a piece can be seen leaving it and arriving; a widget at rest
    /// sits lower, among the windows.
    private static let travelLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)

    /// The windows that pictures of widgets fly in, while they do.
    private var stages: [Piece: NSPanel] = [:]

    /// A picture of a view as it is drawn now.
    private func picture(of view: NSView) -> CGImage? {
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap.cgImage
    }

    /// Carries a widget between its place in the Dock and its place on the screen.
    ///
    /// What travels is a picture of the widget, not the widget: a window resized on its
    /// way has to lay itself out and draw itself afresh at every step, on the main thread,
    /// and it cannot do that sixty times a second, so the journey is seen as a jump. A
    /// picture is moved, scaled and uncovered by the graphics system alone, with nothing
    /// to lay out or draw on the way, and so it is smooth whatever else Relay is doing.
    ///
    /// In the Dock the picture is cut down to its top strip, which is the bar, at the
    /// bar's size; on the way out it grows to the widget's width and is uncovered
    /// downwards to its full height. `toWidget` is the direction; the picture is of the
    /// widget either way.
    private func fly(
        _ piece: Piece, picture: CGImage, tile: CGImage?, dock: NSRect, widget: NSRect, toWidget: Bool, isClear: Bool,
        then finish: @escaping @MainActor () -> Void
    ) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return finish() }
        let stageFrame = dock.union(widget).insetBy(dx: -60, dy: -60)
        let stage = NSPanel(contentRect: stageFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        stage.isOpaque = false
        stage.backgroundColor = .clear
        stage.hasShadow = false
        // The system fades a window out when it is put away. This one must simply be gone,
        // or its picture is seen dissolving over the tile that has taken its place.
        stage.animationBehavior = .none
        stage.ignoresMouseEvents = true
        stage.isReleasedWhenClosed = false
        // Over the Dock, so the widget is seen leaving it and arriving.
        stage.level = Self.travelLevel
        stage.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let root = NSView(frame: NSRect(origin: .zero, size: stageFrame.size))
        root.wantsLayer = true
        stage.contentView = root
        stages[piece] = stage

        // The two ends of the journey, as the card's own geometry.
        let scale = dock.width / widget.width
        let strip = min(widget.height, dock.height / scale)
        func centre(_ rect: NSRect) -> CGPoint { CGPoint(x: rect.midX - stageFrame.minX, y: rect.midY - stageFrame.minY) }
        struct End {
            var height: CGFloat
            var scale: CGFloat
            var position: CGPoint
            var corner: CGFloat
            /// Where the middle of the picture is, measured up from the foot of the card.
            var pin: CGFloat
        }
        // On a widget the bar sits a little below the top edge. In the Dock the card shows
        // the bar and nothing else, so the picture is drawn up by that much: what lands in
        // the Dock is then the bar exactly, line for line with the tile that takes its place.
        let drop = piece == .clock ? 0 : widget.width * WidgetBar.drop
        let inDock = End(
            height: strip, scale: scale, position: centre(dock), corner: dock.height * FaceCanvas.cornerRadiusRatio / scale,
            pin: strip + drop - widget.height / 2)
        let asWidget = End(
            height: widget.height, scale: 1, position: centre(widget), corner: widget.width * Self.corner(of: piece),
            pin: widget.height / 2)
        let (from, to) = toWidget ? (inDock, asWidget) : (asWidget, inDock)

        // The card is the shape; the picture is pinned to its top edge, so that as the card
        // grows taller more of the picture comes into view beneath what was showing.
        let card = CALayer()
        card.masksToBounds = true
        card.cornerCurve = .continuous
        // A style with no ground of its own has the glass behind it for one; in flight,
        // something like it.
        // A widget casts a shadow and a Dock tile does not. The card casts one that is
        // gone by the time it is in the Dock, so the shadow neither vanishes as the widget
        // sets off nor is suddenly there when it arrives.
        let shade = CALayer()
        shade.cornerCurve = .continuous
        shade.backgroundColor = isClear ? nil : NSColor.black.cgColor
        shade.shadowColor = NSColor.black.cgColor
        shade.shadowOpacity = isClear ? 0 : 0.3
        shade.shadowRadius = 16
        shade.shadowOffset = CGSize(width: 0, height: -9)
        let image = CALayer()
        if isClear {
            let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            image.backgroundColor = NSColor(white: isDark ? 0.2 : 0.92, alpha: 0.86).cgColor
        }
        image.contents = picture
        image.contentsGravity = .resize
        image.bounds = CGRect(origin: .zero, size: widget.size)
        card.addSublayer(image)
        // The top of a widget is like the Dock tile but is not the Dock tile: a style may
        // frame the two differently. So a picture of the tile itself lies over the strip
        // and comes into view as the card nears the Dock. What lands is then the tile, to
        // the pixel, and nothing changes when the real one takes its place.
        let bar = CALayer()
        bar.contents = tile
        bar.contentsGravity = .resize
        bar.bounds = CGRect(x: 0, y: 0, width: widget.width, height: strip)
        card.addSublayer(bar)
        // Once the tile's picture is in view the widget's goes altogether, so that nothing
        // of it shows past the tile's edges or through a style that is clear.
        let fades = tile != nil
        func apply(_ end: End) {
            card.bounds = CGRect(x: 0, y: 0, width: widget.width, height: end.height)
            card.position = end.position
            card.transform = CATransform3DMakeScale(end.scale, end.scale, 1)
            card.cornerRadius = end.corner
            shade.bounds = card.bounds
            shade.position = card.position
            shade.transform = card.transform
            shade.cornerRadius = card.cornerRadius
            shade.opacity = end.scale != 1 ? 0 : 1
            image.position = CGPoint(x: widget.width / 2, y: end.pin)
            image.opacity = fades && end.scale != 1 ? 0 : 1
            bar.position = CGPoint(x: widget.width / 2, y: end.height - strip / 2)
            bar.opacity = end.scale != 1 ? 1 : 0
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(from)
        root.layer?.addSublayer(shade)
        root.layer?.addSublayer(card)
        CATransaction.commit()
        stage.orderFrontRegardless()

        // One spring for every property, so they keep step with one another.
        func spring(_ key: String, _ from: Any, _ to: Any) -> CASpringAnimation {
            let animation = CASpringAnimation(keyPath: key)
            animation.mass = 1
            animation.stiffness = 330
            // A little life on the way out. On the way back it must not overshoot: it is
            // going into a slot, and anything past the slot is seen as missing it. 36.4 is
            // the damping at which this spring just does not.
            animation.damping = toWidget ? 30 : 36.4
            animation.fromValue = from
            animation.toValue = to
            // A spring takes long to be perfectly still, and nothing can be seen of the
            // last of it; the tile should not be kept waiting on that.
            animation.duration = min(animation.settlingDuration, 0.5)
            // Going back, the picture waits over the widget until the widget is out from
            // behind it (see `sendBack`), or the two are seen apart for a moment.
            if !toWidget {
                animation.beginTime = CACurrentMediaTime() + 0.07
                animation.fillMode = .backwards
            }
            return animation
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                finish()
                // The real thing is in place, and has been drawn there, before its picture
                // is taken away: a few frames' grace, since the two are alike.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    stage.orderOut(nil)
                    if self?.stages[piece] === stage { self?.stages[piece] = nil }
                }
            }
        }
        for layer in [card, shade] {
            layer.add(spring("bounds.size.height", from.height, to.height), forKey: "height")
            layer.add(spring("transform.scale", from.scale, to.scale), forKey: "scale")
            layer.add(spring("position", NSValue(point: from.position), NSValue(point: to.position)), forKey: "position")
            layer.add(spring("cornerRadius", from.corner, to.corner), forKey: "corner")
        }
        image.add(spring("position.y", from.pin, to.pin), forKey: "pin")
        bar.add(spring("position.y", from.height - strip / 2, to.height - strip / 2), forKey: "pin")
        // The change from one picture to the other is quick and is made near the Dock,
        // where the card is small and moving: first the tile comes in over the widget,
        // then the widget goes from under it. Times are in seconds from the Dock end.
        func change(_ layer: CALayer, atDock: Float, from start: Double, to end: Double) {
            let total = spring("opacity", 0, 0)
            let animation = CAKeyframeAnimation(keyPath: "opacity")
            animation.duration = total.duration
            animation.beginTime = total.beginTime
            animation.fillMode = total.fillMode
            let (a, b) = (start / total.duration, end / total.duration)
            animation.keyTimes = (toWidget ? [0, a, b, 1] : [0, 1 - b, 1 - a, 1]).map { NSNumber(value: $0) }
            animation.values = toWidget ? [atDock, atDock, 1 - atDock, 1 - atDock] : [1 - atDock, 1 - atDock, atDock, atDock]
            layer.add(animation, forKey: "fade")
        }
        // ponytail: fixed times against a capped 0.5 s spring; derive from the spring if its tuning changes.
        change(bar, atDock: 1, from: toWidget ? 0.06 : 0.32, to: toWidget ? 0.14 : 0.38)
        change(shade, atDock: 0, from: toWidget ? 0 : 0.26, to: toWidget ? 0.06 : 0.32)
        if fades { change(image, atDock: 0, from: toWidget ? 0 : 0.26, to: toWidget ? 0.06 : 0.32) }
        CATransaction.setDisableActions(true)
        apply(to)
        CATransaction.commit()
    }

    /// Called when a piece leaves the Dock or returns, so that any panel open over its old
    /// place can be put away.
    var onWidgetChange: (() -> Void)?

    /// `start` is where the piece is in the Dock, when it is leaving it before the user's
    /// eyes; a widget put back at launch simply appears where it was left.
    private func popOut(_ piece: Piece, to frame: NSRect, from start: NSRect? = nil) {
        // Made at the size and place it will have. It is never resized on its way there.
        let widget = NSPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        widget.isOpaque = false
        widget.backgroundColor = .clear
        widget.hasShadow = true
        widget.hidesOnDeactivate = false
        widget.isReleasedWhenClosed = false
        // Above ordinary windows and on every desktop: a widget is there to be glanced at.
        widget.level = .floating
        widget.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        widget.contentMinSize = NSSize(width: Self.widgetSides.lowerBound, height: Self.widgetSides.lowerBound)
        widget.contentMaxSize = NSSize(width: Self.widgetSides.upperBound, height: Self.widgetSides.upperBound)

        // A widget is not the Dock tile moved: it is a square of its own with more to say.
        // The whole of it is one control, as the tile is, and it can be dragged about.
        let surface = SurfaceView(frame: NSRect(origin: .zero, size: frame.size))
        surface.dragsWindow = true
        surface.menuProvider = { [weak self] in self?.menuProvider?() }
        surface.onDoubleClick = { [weak self] in self?.toggleWidget(piece) }
        surface.onClick = { [weak self] in
            switch piece {
            case .bar: self?.onClick?()
            case .cpu: self?.onCPUClick?()
            case .clock: self?.onClockClick?()
            case .checks: self?.onChecksClick?()
            }
        }
        let glass = NSGlassEffectView()
        glass.style = .regular
        let content = widgetContent(for: piece)
        surface.onPressChange = { [weak content] isPressed in content?.animator().alphaValue = isPressed ? 0.6 : 1 }
        for layer in [glass, content] {
            layer.frame = surface.bounds
            layer.autoresizingMask = [.width, .height]
            surface.addSubview(layer)
        }
        widget.contentView = surface
        widgets[piece] = widget
        widgetGlass[piece] = glass

        // The whole widget is cut to one shape, with the smooth corners the styles are
        // drawn with: the glass behind and the style in front then share a single edge,
        // and nothing of one shows round the corners of the other.
        surface.wantsLayer = true
        surface.layer?.cornerCurve = .continuous
        surface.layer?.masksToBounds = true
        func corner(_ size: NSSize) -> CGFloat { min(size.width, size.height) * Self.corner(of: piece) }
        surface.layer?.cornerRadius = corner(frame.size)

        // Remembered wherever it is left, and its corners kept in proportion as it grows.
        let remember: @Sendable (Notification) -> Void = { [weak self, weak widget, weak glass] _ in
            MainActor.assumeIsolated {
                guard let self, let widget else { return }
                glass?.cornerRadius = min(widget.frame.width, widget.frame.height) * Self.corner(of: piece)
                widget.contentView?.layer?.cornerRadius = min(widget.frame.width, widget.frame.height) * Self.corner(of: piece)
                widget.invalidateShadow()
                // Where it rests, not where it happens to be on its way out or back.
                guard !self.travelling.contains(piece) else { return }
                UserDefaults.standard.set(NSStringFromRect(widget.frame), forKey: Self.widgetKey(piece))
            }
        }
        widgetObservers[piece] = [NSWindow.didResizeNotification, NSWindow.didMoveNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: widget, queue: .main, using: remember)
        }
        glass.cornerRadius = min(frame.width, frame.height) * Self.corner(of: piece)
        UserDefaults.standard.set(NSStringFromRect(frame), forKey: Self.widgetKey(piece))
        updateGlass()
        // Its place in the Dock is kept by its outline while it is out.
        let tile = self.surface(for: piece)
        guard let start else {
            tile.isHidden = true
            return widget.orderFrontRegardless()
        }
        // It is put in place unseen and given a turn of the run loop to draw itself. Then
        // a picture of it leaves the Dock in the tile's stead, and when the picture has
        // arrived the widget itself is shown where the picture came to rest.
        travelling.insert(piece)
        widget.alphaValue = 0
        widget.orderFrontRegardless()
        DispatchQueue.main.async { [weak self, weak widget] in
            guard let self, let widget, let view = widget.contentView else { return }
            let arrive: @MainActor () -> Void = { [weak self, weak widget] in
                widget?.alphaValue = 1
                self?.travelling.remove(piece)
            }
            let bar = self.picture(of: tile)
            tile.isHidden = true
            guard let picture = self.picture(of: view) else { return arrive() }
            self.fly(
                piece, picture: picture, tile: bar, dock: start, widget: frame, toWidget: true,
                isClear: self.widgetGlass[piece]?.isHidden == false, then: arrive)
        }
    }

    /// Where the piece belongs in the Dock, on the screen and within the overlay.
    private func home(of piece: Piece) -> (screen: NSRect, local: NSRect)? {
        guard isOnDock, panel.isVisible, let ghost = ghosts[piece], ghost.frame.height > 0 else { return nil }
        return (panel.convertToScreen(ghost.frame), ghost.frame)
    }

    private func sendBack(_ piece: Piece) {
        guard let widget = widgets[piece] else { return }
        let finish: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            self.widgets[piece] = nil
            self.travelling.remove(piece)
            self.widgetObservers.removeValue(forKey: piece)?.forEach(NotificationCenter.default.removeObserver)
            UserDefaults.standard.removeObject(forKey: Self.widgetKey(piece))
            if piece == .clock { self.widgetClock = nil }
            self.widgetGlass[piece] = nil
            // The tile is shown again exactly on its own spot, so there is nothing to jump from.
            let surface = self.surface(for: piece)
            if let home = self.home(of: piece) {
                surface.frame = home.local
                surface.isHidden = false
            }
            widget.orderOut(nil)
            // Its place is confirmed on the next pass, in case the Dock moved meanwhile.
            self.settled = nil
            self.updateGlass()
        }
        // A picture of it goes back into its place in the Dock, and the tile is shown when
        // the picture gets there; away from the Dock it just goes.
        guard let home = home(of: piece), let view = widget.contentView, let picture = picture(of: view) else {
            return finish()
        }
        travelling.insert(piece)
        let isClear = widgetGlass[piece]?.isHidden == false
        // The tile is drawn where it will be, unseen, to have its picture taken.
        let tile = surface(for: piece)
        tile.frame = home.local
        tile.isHidden = false
        let bar = self.picture(of: tile)
        tile.isHidden = true
        fly(piece, picture: picture, tile: bar, dock: home.screen, widget: widget.frame, toWidget: false, isClear: isClear, then: finish)
        // The widget steps out from behind its picture once the picture is on the screen,
        // which is a frame or two after it was asked for; sooner, and there is a blink.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak widget] in widget?.alphaValue = 0 }
    }

    /// Puts back on the screen the pieces that were widgets when Relay last ran.
    private func restoreWidgets() {
        for piece in Piece.allCases {
            guard let saved = UserDefaults.standard.string(forKey: Self.widgetKey(piece)) else { continue }
            var frame = NSRectFromString(saved)
            // A screen that has since gone would leave it out of reach.
            guard frame.height >= 20, NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) else { continue }
            // One saved before widgets were square, or out of range, is made a square of a
            // sensible size about the same top-left corner.
            let side = min(max(min(frame.width, frame.height), Self.widgetSides.lowerBound), Self.widgetSides.upperBound)
            let square = abs(frame.width - frame.height) < 1 ? side : Self.widgetSide
            frame = NSRect(x: frame.minX, y: frame.maxY - square, width: square, height: square)
            popOut(piece, to: frame)
        }
    }

    /// The clock's face on its widget, kept to time alongside the one in the Dock.
    private var widgetClock: ClockFaceView?

    /// What a widget shows: more than its tile in the Dock has room for.
    private func widgetContent(for piece: Piece) -> NSView {
        switch piece {
        case .bar:
            let hosting = NSHostingView(rootView: MemoryWidgetView(model: model))
            hosting.sizingOptions = []
            return hosting
        case .cpu:
            let hosting = NSHostingView(rootView: CPUWidgetView(model: model))
            hosting.sizingOptions = []
            return hosting
        case .checks:
            let hosting = NSHostingView(rootView: ChecksWidgetView(model: checks))
            hosting.sizingOptions = []
            return hosting
        case .clock:
            // The face itself, at a size where it draws its numerals and fine marks.
            let face = ClockFaceView(frame: .zero)
            face.isOnGlass = true
            widgetClock = face
            refreshClock()
            return face
        }
    }

    /// What stands in the Dock for a piece while it is out: the faint outline of its shape.
    private var ghosts: [Piece: GhostView] = [:]

    /// A piece that is out leaves its outline behind in the Dock, so the space reads as
    /// its place and not as a hole. Away from the Dock there is no place to mark.
    private func updateGhosts() {
        for piece in Piece.allCases {
            let place: NSRect? =
                switch piece {
                case .bar: settled?.bar
                case .cpu: settled?.cpu
                case .clock: settled?.clock
                case .checks: settled?.checks
                }
            // The outline comes and goes gently; the piece itself is what is being watched.
            let hides = widgets[piece] == nil || !isOnDock || place == nil
            guard let ghost = ghosts[piece], ghost.isHidden != hides else { continue }
            if hides {
                ghost.isHidden = true
            } else {
                ghost.alphaValue = 0
                ghost.isHidden = false
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.3
                    ghost.animator().alphaValue = 1
                }
            }
        }
    }

    /// The pane of glass behind each widget, which only a style with no ground of its own
    /// has any use for.
    private var widgetGlass: [Piece: NSGlassEffectView] = [:]

    /// Glass of its own for each piece that is not on the Dock's.
    private func updateGlass() {
        updateGhosts()
        widgetGlass[.bar]?.isHidden = !model.style.isClear
        widgetGlass[.cpu]?.isHidden = !model.style.isClear
        widgetGlass[.clock]?.isHidden = !clockView.face.isClear
        widgetGlass[.checks]?.isHidden = !checks.style.isClear
        for (glass, content) in [(glass, content), (cpuGlass, cpuContent)] {
            glass.isHidden = isOnDock || !model.style.isClear
            content.isOnDock = isOnDock
            content.needsDisplay = true
        }
        clockGlass.isHidden = isOnDock || !clockView.face.isClear
        checksGlass.isHidden = isOnDock || !checks.style.isClear
        checksView.isOnDock = isOnDock
    }

    init(model: MemoryModel, clock: ClockModel, checks: ChecksModel, watchdog: WatchdogModel) {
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
        cpuGlass.style = .regular
        clockGlass.style = .regular
        checksGlass.style = .regular
        // On the Dock or off it, there is always glass behind the clock.
        clockView.isOnGlass = true

        barSurface.onClick = { [weak self] in self?.onClick?() }
        cpuSurface.onClick = { [weak self] in self?.onCPUClick?() }
        clockSurface.onClick = { [weak self] in self?.onClockClick?() }
        checksSurface.onClick = { [weak self] in self?.onChecksClick?() }
        let pieces: [(SurfaceView, NSGlassEffectView, NSView)] = [
            (barSurface, glass, content), (cpuSurface, cpuGlass, cpuContent), (clockSurface, clockGlass, clockView),
            (checksSurface, checksGlass, checksView),
        ]
        root = NSView(frame: panel.contentLayoutRect)
        for piece in Piece.allCases {
            surface(for: piece).onDoubleClick = { [weak self] in self?.toggleWidget(piece) }
            // Beneath the pieces, and shown only while its piece is out.
            let ghost = GhostView(frame: .zero)
            ghost.isHidden = true
            ghost.onDoubleClick = { [weak self] in self?.toggleWidget(piece) }
            ghost.menuProvider = { [weak self] in self?.menuProvider?() }
            ghosts[piece] = ghost
            root.addSubview(ghost)
        }
        for (surface, glass, content) in pieces {
            surface.menuProvider = { [weak self] in self?.menuProvider?() }
            // Feedback on press, not on release.
            surface.onPressChange = { [weak content] isPressed in
                content?.animator().alphaValue = isPressed ? 0.6 : 1
            }
            for layer in [glass, content] {
                layer.frame = surface.bounds
                layer.autoresizingMask = [.width, .height]
                surface.addSubview(layer)
            }
            root.addSubview(surface)
        }
        watchdogSurface.onClick = { [weak self] in self?.onWatchdogClick?() }
        watchdogSurface.menuProvider = { [weak self] in self?.menuProvider?() }
        let watchdogTile = NSHostingView(rootView: WatchdogTile(model: watchdog))
        watchdogTile.sizingOptions = []
        watchdogTile.frame = watchdogSurface.bounds
        watchdogTile.autoresizingMask = [.width, .height]
        watchdogSurface.onPressChange = { [weak watchdogTile] isPressed in
            watchdogTile?.animator().alphaValue = isPressed ? 0.6 : 1
        }
        watchdogSurface.addSubview(watchdogTile)
        watchdogSurface.isHidden = true
        root.addSubview(watchdogSurface)
        panel.contentView = root

        refresh()
        model.onChange = { [weak self] in self?.refresh() }
        refreshClock()
        clock.onChange = { [weak self] in self?.refreshClock() }
        refreshChecks()
        checks.onChange = { [weak self] in self?.refreshChecks() }
        restoreWidgets()
    }

    /// Hands the newest state of the checks to their tile, which redraws itself if it shows.
    private func refreshChecks() {
        checksView.show(ChecksBarContent(model: checks), style: checks.style)
        updateGlass()
    }

    /// Hands the newest readings to the two bars, which redraw themselves.
    private func refresh() {
        content.reading = .memory(model.snapshot, model.history)
        cpuContent.reading = .cpu(model.cpu, model.cpuHistory)
        if content.style.id != model.style.id {
            content.style = model.style
            cpuContent.style = model.style
            // A style with a ground of its own wants no glass behind it.
            updateGlass()
        }
        content.needsDisplay = true
        cpuContent.needsDisplay = true
    }

    /// Hands the time and the user's choices to the clock, which redraws itself if they show.
    private func refreshClock() {
        let settings = clock.settings
        clockView.show(clock.face, reading: clock.reading, label: settings.label, uses24Hour: settings.uses24Hour)
        widgetClock?.show(clock.face, reading: clock.reading, label: settings.label, uses24Hour: settings.uses24Hour)
        clockGlass.isHidden = isOnDock || !clockView.face.isClear
        widgetGlass[.clock]?.isHidden = !clockView.face.isClear
    }

    /// Puts the pieces in their Dock slot. With no slot (no spacers yet, or no Accessibility
    /// access) they wait in the bottom-right corner so they are still visible and the menu
    /// can finish the setup. While the Dock itself is off screen they hide with it.
    func place(in slot: DockLocator.Slot) {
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
            // A piece that is out as a widget keeps its own size and place.
            for piece in Piece.allCases where widgets[piece] == nil {
                glass(for: piece).cornerRadius = target.bar.height * BarContentView.cornerRadiusRatio
            }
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
            let places: [(Piece, NSRect?)] = [(.bar, target.bar), (.cpu, target.cpu), (.clock, target.clock), (.checks, target.checks)]
            for (piece, place) in places {
                let local = place?.offsetBy(dx: -frame.minX, dy: -frame.minY)
                if let local { ghosts[piece]?.frame = local }
                guard widgets[piece] == nil else { continue }
                let surface = surface(for: piece)
                surface.isHidden = place == nil
                if let local { surface.frame = local }
            }
            watchdogSurface.isHidden = target.watchdog == nil
            if let place = target.watchdog { watchdogSurface.frame = place.offsetBy(dx: -frame.minX, dy: -frame.minY) }
            settled = target
            updateGhosts()
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        layout = target
    }

    private func setOnDock(_ isOnDock: Bool) {
        guard self.isOnDock != isOnDock else { return }
        self.isOnDock = isOnDock
        updateGlass()
    }

    /// The memory bar across the first three spacers, the processor's across the next three,
    /// then the clock on one and the checks across the last three, each the same height as
    /// the icons beside it and on the same line, so they read as icons, three of them wide. Nil while the Dock is off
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
        // It is the processor that goes without, so that what was there stays where it was.
        let hasCPU = spacers.count >= DockSlot.spacerCount
        let clock = DockSlot.barSpacers * (hasCPU ? 2 : 1)
        let checks = clock + 1..<clock + 1 + DockSlot.barSpacers
        let watchdog = checks.upperBound
        let layout = Layout(
            bar: piece(from: first, to: spacers[DockSlot.barSpacers - 1]),
            cpu: hasCPU ? piece(from: spacers[DockSlot.barSpacers], to: spacers[clock - 1]) : nil,
            clock: spacers.count > clock ? piece(from: spacers[clock], to: spacers[clock]) : nil,
            checks: spacers.count >= checks.upperBound
                ? piece(from: spacers[checks.lowerBound], to: spacers[checks.upperBound - 1]) : nil,
            watchdog: spacers.count > watchdog ? piece(from: spacers[watchdog], to: spacers[watchdog]) : nil)
        guard layout.bar.height >= 24, NSScreen.screens.contains(where: { $0.frame.contains(layout.frame) })
        else { return nil }
        return layout
    }

    private static func looseLayout() -> Layout? {
        guard let screen = NSScreen.screens.first else { return nil }
        let watchdog = NSRect(
            x: screen.frame.maxX - looseMargin - looseSize.height, y: screen.frame.minY + looseMargin,
            width: looseSize.height, height: looseSize.height)
        let checks = NSRect(
            x: watchdog.minX - looseGap - looseSize.width, y: watchdog.minY,
            width: looseSize.width, height: looseSize.height)
        let clock = NSRect(
            x: checks.minX - looseGap - looseSize.height, y: checks.minY, width: looseSize.height,
            height: looseSize.height)
        let cpu = NSRect(
            x: clock.minX - looseGap - looseSize.width, y: clock.minY, width: looseSize.width,
            height: looseSize.height)
        let bar = cpu.offsetBy(dx: -looseGap - looseSize.width, dy: 0)
        return Layout(bar: bar, cpu: cpu, clock: clock, checks: checks, watchdog: watchdog)
    }
}

/// What a piece leaves in the Dock while it is out on the screen as a widget: a faint
/// dashed outline of its shape and an arrow pointing the way it went. Double-clicking it
/// calls the piece home.
final class GhostView: NSView {
    var onDoubleClick: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        toolTip = "Out as a widget. Double-click to bring it back."
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let unit = bounds.height / 48
        let outline = bounds.insetBy(dx: 0.75 * unit, dy: 0.75 * unit)
        let shape = CGPath(
            roundedRect: outline, cornerWidth: outline.height * FaceCanvas.cornerRadiusRatio,
            cornerHeight: outline.height * FaceCanvas.cornerRadiusRatio, transform: nil)
        context.addPath(shape)
        context.setStrokeColor(NSColor.labelColor.withAlphaComponent(0.22).cgColor)
        context.setLineWidth(1.2 * unit)
        context.setLineDash(phase: 0, lengths: [4 * unit, 3.5 * unit])
        context.strokePath()

        let configuration = NSImage.SymbolConfiguration(pointSize: 13 * unit, weight: .medium)
            .applying(.init(paletteColors: [NSColor.labelColor.withAlphaComponent(0.26)]))
        guard
            let arrow = NSImage(systemSymbolName: "arrow.up.forward", accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        else { return }
        arrow.draw(
            in: NSRect(
                x: bounds.midX - arrow.size.width / 2, y: bounds.midY - arrow.size.height / 2,
                width: arrow.size.width, height: arrow.size.height))
    }

    override func setFrameSize(_ newSize: NSSize) {
        let isChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if isChanged { needsDisplay = true }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        !isHidden && frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?() }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityLabel() -> String? { "Out as a widget. Double-click to bring it back to the Dock." }
}

/// Bar content, in the manner of a system widget: a quiet caption, the reading as the one
/// prominent figure, and the running graph as a soft sparkline beneath them.
///
/// Drawn with Core Graphics rather than SwiftUI: this view repaints twice a second for as
/// long as the Mac is on, and the SwiftUI version spent about 5% of a core doing it.
final class BarContentView: NSView {
    /// The bar's corners match the icons beside it.
    static let cornerRadiusRatio = FaceCanvas.cornerRadiusRatio

    /// Which of the two this bar is, and what it reads now.
    var reading = BarReading.memory(nil, PressureHistory(capacity: 2))
    /// The style it is drawn in. Relay's own is drawn here; the others draw themselves.
    var style = MemoryStyles.fallback
    /// True while the bar sits in its Dock slot, on the Dock's own glass.
    var isOnDock = false
    /// Set on a widget: the bar is the head of a square, and its style covers all of it.
    var isWidget = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // Everything below is the bar; on a widget that is the head of the view, not all of it.
        let whole = self.bounds
        let bounds = isWidget ? WidgetBar.rect(in: whole) : whole
        guard style.id == MemoryStyles.fallback.id else {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            context.saveGState()
            style.draw(
                MemoryCanvas(
                    context: context, rect: bounds, reading: reading, isDark: isDark, isOnDock: isOnDock, area: isWidget ? whole : nil))
            context.restoreGState()
            return
        }
        // Designed at 48 pt tall (a 59 pt Dock tile); everything scales with the Dock.
        let unit = bounds.height / 48
        if isOnDock { Self.drawEdgeLight(in: context, bounds: whole) }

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
        Sparkline.draw(reading.history, in: context, rect: graph, unit: unit)
    }

    /// On the Dock the bar has no fill of its own: the Dock's glass is the surface. Only the
    /// light an edge of glass would catch is drawn - a faint sheen and a bright rim.
    nonisolated static func drawEdgeLight(in context: CGContext, bounds: NSRect) {
        let shape = RoundedRectangle(cornerRadius: bounds.height * WidgetBar.cornerRatio(for: bounds), style: .continuous)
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

    /// "Memory Pressure" or "CPU Usage" on the left, the percentage on the right, on one baseline.
    private func drawReading(left: CGFloat, right: CGFloat, baseline: CGFloat, unit: CGFloat) {
        let captionFont = NSFont.systemFont(ofSize: 10.5 * unit, weight: .medium)
        let figureFont = Self.rounded(ofSize: 16 * unit)
        let signFont = Self.rounded(ofSize: 10.5 * unit)

        let figure = NSAttributedString(
            string: reading.value.map { "\(Int(($0 * 100).rounded()))" } ?? "–",
            attributes: [.font: figureFont, .foregroundColor: NSColor.labelColor, .kern: -0.2 * unit])
        let sign = NSAttributedString(
            string: "%", attributes: [.font: signFont, .foregroundColor: NSColor.secondaryLabelColor])
        let caption = NSAttributedString(
            string: reading.caption,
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
    override func accessibilityLabel() -> String? { reading.caption }
    override func accessibilityValue() -> Any? {
        reading.value.map { "\(Int(($0 * 100).rounded())) percent" } ?? "unavailable"
    }
}
