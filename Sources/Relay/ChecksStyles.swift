import AppKit
import PRKit
import SwiftUI

/// One way of drawing the checks bar, as a watch face is one way of drawing the clock.
struct ChecksStyle: Identifiable, Sendable {
    let id: String
    let name: String
    /// Where the look comes from, shown under its name in the gallery.
    let style: String
    /// Whether it has no ground of its own and needs glass behind it.
    let isClear: Bool
    let draw: @Sendable (ChecksCanvas) -> Void
    /// Whether its ground is dark, so that what is written on it beneath the bar should be
    /// light; nil for a ground that follows the appearance around it.
    var groundIsDark: Bool?
}

/// The drawing surface handed to a style. Styles are designed on a bar 48 units tall with
/// the origin at the bottom left, and every measurement is in those units, so one
/// description draws at any size. The bar in the Dock is about 176 units wide.
struct ChecksCanvas {
    let context: CGContext
    let rect: CGRect
    let content: ChecksBarContent
    let isDark: Bool
    /// True while the bar sits on glass that is not its own.
    let isOnDock: Bool
    /// The whole of what the style is to cover, when that is more than the bar: on a
    /// widget the bar is the top of a square, and its ground runs on down beneath it.
    var area: CGRect?

    enum Align { case left, center, right }

    /// Everything the style covers: the bar, or the widget the bar heads.
    var full: CGRect { area ?? rect }
    /// How far below the bar's foot the ground runs, in units: 0 in the Dock, and less
    /// than that on a widget. What reaches the foot of the bar should reach here instead.
    var floor: CGFloat { (full.minY - rect.minY) / unit }
    /// The height of everything the style covers, in units: 48 in the Dock.
    var span: CGFloat { full.height / unit }

    var unit: CGFloat { rect.height / 48 }
    var width: CGFloat { rect.width / unit }
    /// Whether there is a pull request with checks to draw.
    var hasChecks: Bool { !content.segments.isEmpty }

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit)
    }

    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(origin: point(x, y), size: CGSize(width: width * unit, height: height * unit))
    }

    // MARK: Colour

    var primary: NSColor { isDark ? NSColor(white: 1, alpha: 0.92) : NSColor(white: 0, alpha: 0.85) }
    var secondary: NSColor { isDark ? NSColor(white: 1, alpha: 0.58) : NSColor(white: 0, alpha: 0.52) }
    var tertiary: NSColor { isDark ? NSColor(white: 1, alpha: 0.36) : NSColor(white: 0, alpha: 0.34) }

    func color(_ state: Check.State) -> NSColor { ChecksStyles.color(for: state, isDark: isDark) }

    /// A running check's colour, dimmed on every other second.
    func breathing(_ color: NSColor, _ state: Check.State) -> NSColor {
        state == .running && !content.isLit ? color.withAlphaComponent(color.alphaComponent * 0.45) : color
    }

    // MARK: Ground

    /// The bar's shape: the icons' corners, stretched wide.
    var shape: CGPath {
        RoundedRectangle(cornerRadius: full.height * WidgetBar.cornerRatio(for: full), style: .continuous)
            .path(in: full).cgPath
    }

    /// Fills whatever is clipped with colours running between two points, in units.
    func gradient(_ colors: [NSColor], from start: CGPoint, to end: CGPoint) {
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map(\.cgColor) as CFArray,
                locations: nil)
        else { return }
        context.drawLinearGradient(
            gradient, start: point(start.x, start.y), end: point(end.x, end.y),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Clips to the bar and fills it from top to bottom.
    func ground(_ top: NSColor, _ bottom: NSColor) {
        context.addPath(shape)
        context.clip()
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [top.cgColor, bottom.cgColor] as CFArray,
                locations: nil)
        else { return }
        // Across the bar, and on in its last colour over whatever lies beneath it.
        context.drawLinearGradient(
            gradient, start: point(0, 48), end: point(0, 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func fill(_ rect: CGRect, _ color: NSColor, radius: CGFloat = 0) {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius * unit, cornerHeight: radius * unit, transform: nil))
        context.setFillColor(color.cgColor)
        context.fillPath()
    }

    // MARK: Type

    func rounded(_ size: CGFloat, _ weight: NSFont.Weight = .semibold) -> NSFont {
        let base = NSFont.monospacedDigitSystemFont(ofSize: size * unit, weight: weight)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size * unit) } ?? base
    }

    func system(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size * unit, weight: weight)
    }

    func mono(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size * unit, weight: weight)
    }

    private func line(_ string: String, _ font: NSFont, _ color: NSColor, kern: CGFloat) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .kern: kern * unit])
    }

    func measure(_ string: String, _ font: NSFont, kern: CGFloat = 0) -> CGFloat {
        string.isEmpty ? 0 : line(string, font, primary, kern: kern).size().width / unit - kern
    }

    /// Draws one line with its baseline at `y`, and returns its width.
    @discardableResult
    func text(
        _ string: String, _ font: NSFont, _ color: NSColor, x: CGFloat, y: CGFloat, align: Align = .left,
        kern: CGFloat = 0
    ) -> CGFloat {
        let width = measure(string, font, kern: kern)
        let left = align == .left ? x : align == .center ? x - width / 2 : x - width
        let origin = point(left, y)
        line(string, font, color, kern: kern).draw(at: NSPoint(x: origin.x, y: origin.y + font.descender))
        return width
    }

    /// The text, shortened with an ellipsis if it is wider than the room for it.
    func fitted(_ string: String, _ font: NSFont, room: CGFloat, kern: CGFloat = 0) -> String {
        guard measure(string, font, kern: kern) > room else { return string }
        var text = string
        while text.count > 1, measure(text + "…", font, kern: kern) > room { text.removeLast() }
        return text.trimmingCharacters(in: .whitespaces) + "…"
    }

    /// The note, shortened to fit.
    func note(_ font: NSFont, room: CGFloat, lowercase: Bool = false) -> String {
        fitted(lowercase ? content.note.lowercased() : content.note, font, room: room)
    }

    /// The longest of the captions that fits, shortened with an ellipsis if none does.
    func caption(_ font: NSFont, fitting room: CGFloat, uppercase: Bool = false, kern: CGFloat = 0) -> String {
        let captions = content.captions.map { uppercase ? $0.uppercased() : $0 }
        if let fits = captions.first(where: { measure($0, font, kern: kern) <= room }) { return fits }
        return fitted(captions.last ?? "", font, room: room, kern: kern)
    }

    /// An SF Symbol in one colour, centred on a point.
    func symbol(_ name: String, x: CGFloat, y: CGFloat, size: CGFloat, _ color: NSColor) {
        let configuration = NSImage.SymbolConfiguration(pointSize: size * unit, weight: .medium)
            .applying(.init(paletteColors: [color]))
        guard
            let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        else { return }
        let centre = point(x, y)
        image.draw(
            in: NSRect(
                x: centre.x - image.size.width / 2, y: centre.y - image.size.height / 2, width: image.size.width,
                height: image.size.height))
    }

    // MARK: Checks

    /// One pill for each check. Past the number that fits as pills, they run together into
    /// one bar whose lengths still say how many of each there are.
    func pills(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, gap: CGFloat = 2, square: Bool = false) {
        let count = CGFloat(content.segments.count)
        guard count > 0 else { return }
        var gap = gap
        var each = (width - gap * (count - 1)) / count
        let isJoined = each < 3
        context.saveGState()
        if isJoined {
            gap = 0
            each = width / count
            context.addPath(
                CGPath(
                    roundedRect: box(x, y, width, height), cornerWidth: square ? 0 : height / 2 * unit,
                    cornerHeight: square ? 0 : height / 2 * unit, transform: nil))
            context.clip()
        }
        for (index, state) in content.segments.enumerated() {
            fill(
                box(x + CGFloat(index) * (each + gap), y, each, height), breathing(color(state), state),
                radius: isJoined || square ? 0 : min(each, height) / 2)
        }
        context.restoreGState()
    }

    /// A white tick or cross on a disc in the colour of the result.
    func mark(passed: Bool, x: CGFloat, y: CGFloat, radius: CGFloat) {
        let centre = point(x, y)
        let r = radius * unit
        context.setFillColor(color(passed ? .passed : .failed).cgColor)
        context.fillEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
        let strokes: [[(CGFloat, CGFloat)]] =
            passed
            ? [[(-0.47, 0.02), (-0.14, -0.32), (0.48, 0.36)]]
            : [[(-0.36, -0.36), (0.36, 0.36)], [(-0.36, 0.36), (0.36, -0.36)]]
        context.setStrokeColor(.white)
        context.setLineWidth(r * 0.32)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes {
            context.addLines(between: stroke.map { CGPoint(x: centre.x + $0.0 * r, y: centre.y + $0.1 * r) })
            context.strokePath()
        }
    }

    /// Part of a circle, clockwise from twelve, both given as fractions of a turn.
    func arc(x: CGFloat, y: CGFloat, radius: CGFloat, width: CGFloat, from: Double, to: Double, _ color: NSColor, cap: CGLineCap = .round) {
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width * unit)
        context.setLineCap(cap)
        context.addArc(
            center: point(x, y), radius: radius * unit, startAngle: .pi / 2 - CGFloat(from) * 2 * .pi,
            endAngle: .pi / 2 - CGFloat(to) * 2 * .pi, clockwise: true)
        context.strokePath()
    }
}

enum ChecksStyles {
    static let all: [ChecksStyle] = [
        ChecksStyle(id: "relay", name: "Relay", style: "Liquid Glass", isClear: true, draw: relay),
        ChecksStyle(id: "orbit", name: "Orbit", style: "Activity ring", isClear: true, draw: orbit),
        ChecksStyle(id: "pipeline", name: "Pipeline", style: "Workflow graph", isClear: true, draw: pipeline),
        ChecksStyle(id: "gauge", name: "Gauge", style: "Progress fill", isClear: false, draw: gauge),
        ChecksStyle(id: "terminal", name: "Terminal", style: "Green phosphor", isClear: false, draw: terminal, groundIsDark: true),
        ChecksStyle(id: "grotesk", name: "Grotesk", style: "Swiss typography", isClear: false, draw: grotesk),
        ChecksStyle(id: "aurora", name: "Aurora", style: "Northern lights", isClear: false, draw: Atmospheres.beam, groundIsDark: true),
        ChecksStyle(id: "horizon", name: "Horizon", style: "Sunrise", isClear: false, draw: Atmospheres.horizon, groundIsDark: true),
        ChecksStyle(id: "lamps", name: "Lamp Panel", style: "Test-rack indicators", isClear: false, draw: Instruments.lampPanel, groundIsDark: true),
        ChecksStyle(id: "display", name: "Stopwatch", style: "Liquid-crystal display", isClear: false, draw: Instruments.checksDisplay, groundIsDark: false),
    ]

    static var fallback: ChecksStyle { all[0] }

    static func style(id: String) -> ChecksStyle {
        all.first { $0.id == id } ?? fallback
    }

    /// The same colour says the same thing on the bar and in the panel.
    static func color(for state: Check.State, isDark: Bool) -> NSColor {
        switch state {
        case .passed:
            isDark
                ? NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1)
                : NSColor(srgbRed: 0.12, green: 0.65, blue: 0.27, alpha: 1)
        case .failed:
            isDark
                ? NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)
                : NSColor(srgbRed: 0.9, green: 0.21, blue: 0.17, alpha: 1)
        case .running: isDark ? NSColor(white: 1, alpha: 0.95) : NSColor(white: 0, alpha: 0.8)
        case .queued, .skipped: isDark ? NSColor(white: 1, alpha: 0.2) : NSColor(white: 0, alpha: 0.16)
        }
    }

    private static let sides: CGFloat = 11

    // MARK: Relay

    /// The twin of the memory bar: a quiet caption, the time as the one prominent figure,
    /// and a pill for every check where the memory bar has its graph.
    static func relay(_ c: ChecksCanvas) {
        if c.isOnDock { BarContentView.drawEdgeLight(in: c.context, bounds: c.full) }
        header(c)
        if c.hasChecks {
            c.pills(x: sides, y: 9, width: c.width - 2 * sides, height: 5)
        } else {
            footnote(c)
        }
    }

    /// The bottom line of a clear style with no checks to draw: why there are none.
    private static func footnote(_ c: ChecksCanvas) {
        let font = c.system(10, .regular)
        c.text(c.note(font, room: c.width - 2 * sides), font, c.tertiary, x: sides, y: 9.5)
    }

    /// The top line the clear styles share: the caption on the left, and on the right the
    /// time with a tick or a cross once it is final, or a symbol when there is no time.
    private static func header(_ c: ChecksCanvas) {
        let figureFont = c.rounded(16)
        let baseline: CGFloat = 41.5 - figureFont.capHeight / c.unit
        let middle = baseline + figureFont.capHeight / c.unit / 2
        var right = c.width - sides
        if c.content.state == nil {
            c.symbol(c.content.symbol, x: right - 7, y: middle, size: 12.5, c.secondary)
            right -= 16
        } else {
            right -= c.text(c.content.figure, figureFont, c.primary, x: right, y: baseline, align: .right, kern: -0.2)
            if c.content.state == .passed || c.content.state == .failed {
                c.mark(passed: c.content.state == .passed, x: right - 9, y: middle, radius: 5)
                right -= 14
            }
        }
        let captionFont = c.system(10.5)
        var caption = c.caption(captionFont, fitting: right - 5 - sides)
        // While checks run there is usually room to say how many are done.
        if c.content.state == .running, c.hasChecks {
            let counted = "\(caption) · \(c.content.count)"
            if c.measure(counted, captionFont) <= right - 5 - sides { caption = counted }
        }
        c.text(caption, captionFont, c.secondary, x: sides, y: baseline)
    }

    // MARK: Orbit

    /// The checks as a ring that closes as they finish, with the time beside it.
    static func orbit(_ c: ChecksCanvas) {
        if c.isOnDock { BarContentView.drawEdgeLight(in: c.context, bounds: c.full) }
        let centre = CGPoint(x: 27, y: 24)
        let radius: CGFloat = 14
        let count = Double(c.content.segments.count)
        if count == 0 {
            c.arc(x: centre.x, y: centre.y, radius: radius, width: 5, from: 0, to: 1, c.color(.queued))
            c.symbol(c.content.symbol, x: centre.x, y: centre.y, size: 10.5, c.secondary)
        } else {
            // Square-ended arcs with a hair between them stay distinct however many there are;
            // past thirty they run together.
            let gap = count > 1 && count <= 30 ? 2.0 / Double(2 * .pi * radius) : 0
            for (index, state) in c.content.segments.enumerated() {
                let from = Double(index) / count + gap / 2
                c.arc(
                    x: centre.x, y: centre.y, radius: radius, width: 4.5, from: from,
                    to: max(from + 0.002, Double(index + 1) / count - gap / 2), c.breathing(c.color(state), state),
                    cap: .butt)
            }
            switch c.content.state {
            case .passed, .failed: c.mark(passed: c.content.state == .passed, x: centre.x, y: centre.y, radius: 6.5)
            default:
                // How many are done; the caption beside it says out of how many.
                let font = c.rounded(11)
                c.text(
                    "\(c.content.finished)", font, c.secondary, x: centre.x,
                    y: centre.y - font.capHeight / c.unit / 2, align: .center)
            }
        }
        let left: CGFloat = 51
        let room = c.width - sides - left
        if c.hasChecks {
            c.text(c.content.figure, c.rounded(19), c.primary, x: left, y: 22.5, kern: -0.3)
            let font = c.system(10)
            var caption = c.caption(font, fitting: room)
            let counted = "\(caption) · \(c.content.count)"
            if c.content.state == .running, c.measure(counted, font) <= room { caption = counted }
            c.text(caption, font, c.secondary, x: left, y: 9.5)
        } else {
            c.text("Checks", c.system(10.5), c.secondary, x: left, y: 26)
            let font = c.system(10, .regular)
            c.text(c.note(font, room: room), font, c.tertiary, x: left, y: 12.5)
        }
    }

    // MARK: Pipeline

    /// The checks as the stages of a workflow, joined by the line they run along.
    static func pipeline(_ c: ChecksCanvas) {
        if c.isOnDock { BarContentView.drawEdgeLight(in: c.context, bounds: c.full) }
        header(c)
        let states = c.content.segments
        guard !states.isEmpty else { return footnote(c) }
        // Too many to tell apart as stages: say it with the pills instead.
        guard states.count <= 18 else {
            c.pills(x: sides, y: 9, width: c.width - 2 * sides, height: 5)
            return
        }
        let y: CGFloat = 12
        let radius = min(4.6, (c.width - 2 * sides) / CGFloat(states.count) * 0.34)
        let first = sides + radius
        let step = states.count > 1 ? (c.width - 2 * (sides + radius)) / CGFloat(states.count - 1) : 0
        func x(_ index: Int) -> CGFloat { states.count > 1 ? first + CGFloat(index) * step : c.width / 2 }
        // The line runs from stage to stage, lit as far as the work has got.
        for index in states.indices.dropLast() {
            c.fill(
                c.box(x(index) + radius, y - 0.6, step - 2 * radius, 1.2),
                index + 1 < c.content.finished ? c.secondary : c.color(.queued))
        }
        for (index, state) in states.enumerated() {
            let centre = c.point(x(index), y)
            let r = radius * c.unit
            let disc = CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r)
            if state == .queued {
                // Not yet reached: an empty stage.
                c.context.setStrokeColor(c.tertiary.cgColor)
                c.context.setLineWidth(1.2 * c.unit)
                c.context.strokeEllipse(in: disc.insetBy(dx: 0.6 * c.unit, dy: 0.6 * c.unit))
            } else {
                c.context.setFillColor(c.breathing(c.color(state), state).cgColor)
                c.context.fillEllipse(in: disc)
            }
        }
    }

    // MARK: Gauge

    /// The whole bar is the progress bar: it fills from the left as checks finish, in the
    /// colour of how things stand.
    static func gauge(_ c: ChecksCanvas) {
        c.ground(
            c.isDark ? NSColor(white: 0.2, alpha: 1) : NSColor(white: 0.93, alpha: 1),
            c.isDark ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.84, alpha: 1))
        let tint: NSColor? =
            switch c.hasChecks ? c.content.state : nil {
            case .running: NSColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 1)
            case .passed: NSColor(srgbRed: 0.16, green: 0.72, blue: 0.3, alpha: 1)
            case .failed: NSColor(srgbRed: 0.93, green: 0.23, blue: 0.19, alpha: 1)
            default: nil
            }
        let filled = c.content.state == .running ? max(0.04, c.content.progress) : 1
        if let tint {
            c.context.saveGState()
            c.context.clip(to: c.box(0, 0, c.width * filled, c.span + c.floor))
            c.ground(tint.blended(withFraction: 0.18, of: .white) ?? tint, tint.blended(withFraction: 0.12, of: .black) ?? tint)
            c.context.restoreGState()
            // A soft edge where the fill has got to.
            if filled < 1 { c.fill(c.box(c.width * filled - 0.5, 0, 1, c.span + c.floor), NSColor(white: 1, alpha: 0.35)) }
        }
        BarContentView.drawEdgeLight(in: c.context, bounds: c.full)

        let captionFont = c.system(10, .semibold)
        guard c.hasChecks else {
            let font = c.system(10, .regular)
            c.text("Checks", captionFont, c.secondary, x: sides, y: 29)
            c.text(c.note(font, room: c.width - 2 * sides - 22), font, c.tertiary, x: sides, y: 13.5)
            c.symbol(c.content.symbol, x: c.width - sides - 8, y: 24, size: 13, c.tertiary)
            return
        }
        // The type is set twice: in the ground's colours, then in white wherever the fill
        // has reached, so it reads on both however far along the fill is.
        let caption = c.caption(captionFont, fitting: c.width - 2 * sides - 34)
        func type(_ loud: NSColor, _ quiet: NSColor) {
            c.text(c.content.figure, c.rounded(21, .bold), loud, x: sides, y: 9.5, kern: -0.4)
            c.text(caption, captionFont, quiet, x: sides, y: 32.5)
            c.text(c.content.count, c.rounded(12), quiet, x: c.width - sides, y: 10.5, align: .right)
        }
        type(c.primary, c.secondary)
        if tint != nil {
            c.context.saveGState()
            c.context.clip(to: c.box(0, 0, c.width * filled, c.span + c.floor))
            type(.white, NSColor(white: 1, alpha: 0.82))
            c.context.restoreGState()
        }
    }

    // MARK: Terminal

    /// A prompt on a green-phosphor tube: the command, the time, and a row of blocks.
    static func terminal(_ c: ChecksCanvas) {
        c.ground(NSColor(srgbRed: 0.03, green: 0.09, blue: 0.05, alpha: 1), NSColor(srgbRed: 0.01, green: 0.04, blue: 0.02, alpha: 1))
        let green = NSColor(srgbRed: 0.3, green: 1, blue: 0.45, alpha: 1)
        let dim = green.withAlphaComponent(0.45)
        let font = c.mono(11, .semibold)
        c.context.setShadow(offset: .zero, blur: 3.5 * c.unit, color: green.withAlphaComponent(0.55).cgColor)
        let prompt = c.text("❯ ", font, dim, x: sides, y: 29.5)
        guard c.hasChecks else {
            let typed = c.text("gh pr checks", font, green, x: sides + prompt, y: 29.5)
            if c.content.isLit { c.fill(c.box(sides + prompt + typed + 2, 27.5, 6, 11), green) }
            let small = c.mono(9.5)
            c.text(c.note(small, room: c.width - 2 * sides, lowercase: true), small, dim, x: sides, y: 11.5)
            return
        }
        let time = c.text(c.content.figure, font, green, x: c.width - sides, y: 29.5, align: .right)
        c.text(c.caption(font, fitting: c.width - 2 * sides - prompt - time - 6), font, green, x: sides + prompt, y: 29.5)
        let count = c.text(c.content.count, c.mono(9.5), dim, x: c.width - sides, y: 10, align: .right)
        // Blocks, as a terminal would draw a progress bar.
        let states = c.content.segments
        let room = c.width - 2 * sides - count - 7
        let each = min(9, room / CGFloat(states.count))
        for (index, state) in states.enumerated() {
            let color: NSColor =
                switch state {
                case .passed: green
                case .failed: NSColor(srgbRed: 1, green: 0.35, blue: 0.3, alpha: 1)
                case .running: c.content.isLit ? green.withAlphaComponent(0.75) : green.withAlphaComponent(0.25)
                default: green.withAlphaComponent(0.16)
                }
            // Too many to keep apart: the blocks close up, and their lengths still add up.
            c.fill(c.box(sides + CGFloat(index) * each, 9.5, each < 3.2 ? each : each - 1.6, 8), color)
        }
    }

    // MARK: Grotesk

    /// Swiss typography: the time set large and heavy, a caption in small capitals, and
    /// progress as a single rule.
    static func grotesk(_ c: ChecksCanvas) {
        let paper = c.isDark ? NSColor(white: 0.07, alpha: 1) : NSColor(srgbRed: 0.96, green: 0.95, blue: 0.92, alpha: 1)
        let ink = c.isDark ? NSColor(white: 0.96, alpha: 1) : NSColor(white: 0.06, alpha: 1)
        let red = NSColor(srgbRed: 0.89, green: 0.02, blue: 0.07, alpha: 1)
        c.ground(paper, paper)
        let small = c.system(7.6, .bold)
        let right = c.width - sides
        guard c.hasChecks else {
            c.text("CHECKS", small, ink, x: sides, y: 33, kern: 1)
            let font = c.system(11, .semibold)
            c.text(c.note(font, room: c.width - 2 * sides), font, ink.withAlphaComponent(0.55), x: sides, y: 14)
            c.fill(c.box(right - 7, 31, 7, 7), red)
            return
        }
        let figure = c.system(27, .black)
        let time = c.text(c.content.figure, figure, ink, x: sides - 1, y: 15, kern: -1.2)
        let room = right - sides - time - 8
        c.text(c.caption(small, fitting: room, uppercase: true, kern: 1), small, ink, x: right, y: 33, align: .right, kern: 1)
        let word: (String, NSColor) =
            switch c.content.state {
            case .passed: ("PASSED", ink)
            case .failed: ("FAILED", red)
            default: (c.content.count, ink.withAlphaComponent(0.55))
            }
        c.text(word.0, small, word.1, x: right, y: 22.5, align: .right, kern: 1)
        // The rule: thin for what is left, thick for what is done.
        let span = c.width - 2 * sides
        c.fill(c.box(sides, 8.6, span, 0.8), ink.withAlphaComponent(0.25))
        let done = c.content.state == .running ? c.content.progress : 1
        c.fill(c.box(sides, 7.5, span * done, 3), c.content.state == .failed ? red : ink)
    }
}
