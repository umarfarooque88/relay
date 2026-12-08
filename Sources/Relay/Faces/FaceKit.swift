import AppKit
import ClockKit
import CoreText
import SwiftUI

/// One way of drawing the clock. A face is a function from the time to a picture of a
/// square tile, so the same face serves the Dock, the gallery and the preview images.
struct WatchFace: Identifiable, Sendable {
    let id: String
    let name: String
    /// The design tradition it comes from, shown under its name in the gallery.
    let style: String
    /// Whether anything on it moves every second; the others are redrawn once a minute.
    let showsSeconds: Bool
    let draw: @Sendable (FaceCanvas) -> Void

    /// Whether the face has no ground of its own and needs glass behind it.
    var isClear: Bool { id == "relay" }
}

/// What a face is asked to show.
struct FaceInput {
    var reading: ClockReading
    var label: String
    var uses24Hour: Bool
    /// The appearance around the tile, for the one face that has no ground of its own.
    var isDark: Bool
    /// True while the tile has glass behind it, the Dock's or its own.
    var isOnGlass: Bool
}

/// The drawing surface handed to a face. Faces are designed on a 48-unit square with the
/// origin at the bottom left (a 59 pt Dock tile gives a 48 pt icon), and every measurement
/// they pass in is in those units, so one description draws at any size.
struct FaceCanvas {
    let context: CGContext
    let rect: CGRect
    let input: FaceInput

    var unit: CGFloat { min(rect.width, rect.height) / 48 }
    /// Large enough for fine print: numerals, minute tracks, engraving.
    var isLarge: Bool { min(rect.width, rect.height) >= 84 }
    var reading: ClockReading { input.reading }

    private var origin: CGPoint {
        let side = min(rect.width, rect.height)
        return CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
    }

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + x * unit, y: origin.y + y * unit)
    }

    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(origin: point(x, y), size: CGSize(width: width * unit, height: height * unit))
    }

    /// A point on a dial centred on the tile: `turn` is clockwise from twelve.
    func dial(_ turn: Double, _ radius: CGFloat, center: CGPoint = CGPoint(x: 24, y: 24)) -> CGPoint {
        let angle = CGFloat(turn) * 2 * .pi
        return point(center.x + radius * sin(angle), center.y + radius * cos(angle))
    }

    // MARK: Tile

    /// The macOS icon grid's corner radius (23.5 on a 103-unit body), so a tile's corners
    /// match the icons beside it.
    static let cornerRadiusRatio: CGFloat = 23.5 / 103

    /// The icon shape every Dock tile has.
    var shape: CGPath {
        let side = min(rect.width, rect.height)
        return RoundedRectangle(cornerRadius: side * Self.cornerRadiusRatio, style: .continuous)
            .path(in: CGRect(origin: origin, size: CGSize(width: side, height: side))).cgPath
    }

    func clipToShape() {
        context.addPath(shape)
        context.clip()
    }

    func fill(_ color: CGColor) {
        context.setFillColor(color)
        context.fill(box(0, 0, 48, 48))
    }

    /// Fills whatever is clipped with a gradient running between two points.
    func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil, from start: CGPoint, to end: CGPoint) {
        guard let gradient = Self.makeGradient(colors, stops) else { return }
        context.drawLinearGradient(
            gradient, start: point(start.x, start.y), end: point(end.x, end.y),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func radialGradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil, center: CGPoint, radius: CGFloat) {
        guard let gradient = Self.makeGradient(colors, stops) else { return }
        let centre = point(center.x, center.y)
        context.drawRadialGradient(
            gradient, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: radius * unit,
            options: [.drawsAfterEndLocation])
    }

    private static func makeGradient(_ colors: [CGColor], _ stops: [CGFloat]?) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: stops)
    }

    /// The light a tile's edge catches, brightest along the top, which seats a face among
    /// the icons beside it. The three values are the brightness at the top, middle and bottom.
    func rim(_ top: CGFloat = 0.34, _ middle: CGFloat = 0.06, _ bottom: CGFloat = 0.12) {
        context.saveGState()
        context.addPath(shape)
        context.clip()
        // Stroked at twice the width and clipped to the shape, which leaves the inner half.
        context.addPath(shape)
        context.setLineWidth(2 * max(1, unit * 0.7))
        context.replacePathWithStrokedPath()
        context.clip()
        gradient(
            [Ink.white(top), Ink.white(middle), Ink.white(bottom)], [0, 0.5, 1],
            from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))
        context.restoreGState()
    }

    // MARK: Shapes

    func disc(_ center: CGPoint, _ radius: CGFloat, _ color: CGColor) {
        context.setFillColor(color)
        context.fillEllipse(in: box(center.x - radius, center.y - radius, 2 * radius, 2 * radius))
    }

    func ring(_ radius: CGFloat, width: CGFloat, _ color: CGColor, center: CGPoint = CGPoint(x: 24, y: 24)) {
        context.setStrokeColor(color)
        context.setLineWidth(width * unit)
        context.strokeEllipse(in: box(center.x - radius, center.y - radius, 2 * radius, 2 * radius))
    }

    /// A straight stroke along a dial radius, for hands and hour marks alike. A negative
    /// `from` puts a tail on the far side of the centre.
    func stroke(
        turn: Double, from: CGFloat, to: CGFloat, width: CGFloat, _ color: CGColor, cap: CGLineCap = .butt
    ) {
        context.setStrokeColor(color)
        context.setLineWidth(width * unit)
        context.setLineCap(cap)
        context.move(to: dial(turn, from))
        context.addLine(to: dial(turn, to))
        context.strokePath()
    }

    /// A hand that narrows from its tail to its tip.
    func taperedHand(turn: Double, tail: CGFloat, length: CGFloat, base: CGFloat, tip: CGFloat, _ color: CGColor) {
        polygon(
            turn: turn, [(-base / 2, -tail), (base / 2, -tail), (tip / 2, length), (-tip / 2, length)], color)
    }

    /// A filled outline given as (across, along) offsets from the centre of the dial,
    /// turned to point along `turn`.
    func polygon(turn: Double, _ points: [(CGFloat, CGFloat)], _ color: CGColor) {
        context.addPath(path(turn: turn, points))
        context.setFillColor(color)
        context.fillPath()
    }

    func path(turn: Double, _ points: [(CGFloat, CGFloat)]) -> CGPath {
        let angle = CGFloat(turn) * 2 * .pi
        let path = CGMutablePath()
        for (index, offset) in points.enumerated() {
            // `along` runs out from the centre; `across` is to its right.
            let x = 24 + offset.1 * sin(angle) + offset.0 * cos(angle)
            let y = 24 + offset.1 * cos(angle) - offset.0 * sin(angle)
            if index == 0 { path.move(to: point(x, y)) } else { path.addLine(to: point(x, y)) }
        }
        path.closeSubpath()
        return path
    }

    /// Part of a circle, clockwise from twelve, with rounded ends.
    func arc(radius: CGFloat, width: CGFloat, from: Double, to: Double, _ color: CGColor) {
        context.setStrokeColor(color)
        context.setLineWidth(width * unit)
        context.setLineCap(.round)
        context.addArc(
            center: point(24, 24), radius: radius * unit, startAngle: .pi / 2 - CGFloat(from) * 2 * .pi,
            endAngle: .pi / 2 - CGFloat(to) * 2 * .pi, clockwise: true)
        context.strokePath()
    }

    func shadowed(_ color: CGColor, blur: CGFloat, dx: CGFloat = 0, dy: CGFloat = 0, _ body: () -> Void) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: dx * unit, height: dy * unit), blur: blur * unit, color: color)
        body()
        context.restoreGState()
    }

    // MARK: Type

    enum Typeface {
        case system(NSFont.Weight)
        case rounded(NSFont.Weight)
        case named(String)
    }

    enum Align { case left, center, right }

    func font(_ typeface: Typeface, _ size: CGFloat) -> NSFont {
        let points = size * unit
        switch typeface {
        case .system(let weight):
            return NSFont.monospacedDigitSystemFont(ofSize: points, weight: weight)
        case .rounded(let weight):
            let base = NSFont.monospacedDigitSystemFont(ofSize: points, weight: weight)
            return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: points) } ?? base
        case .named(let name):
            return NSFont(name: name, size: points) ?? NSFont.systemFont(ofSize: points, weight: .semibold)
        }
    }

    private func line(_ string: String, _ font: NSFont, _ color: CGColor, kern: CGFloat) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            .kern: kern * unit,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
    }

    /// Width in face units, not counting the tracking after the last letter.
    func width(_ string: String, _ font: NSFont, kern: CGFloat = 0) -> CGFloat {
        guard !string.isEmpty else { return 0 }
        return CGFloat(CTLineGetTypographicBounds(line(string, font, Ink.black(1), kern: kern), nil, nil, nil)) / unit
            - kern
    }

    /// Draws one line of text with its baseline at `y`.
    @discardableResult
    func text(
        _ string: String, _ font: NSFont, _ color: CGColor, x: CGFloat, y: CGFloat, align: Align = .center,
        kern: CGFloat = 0
    ) -> CGFloat {
        let width = width(string, font, kern: kern)
        let left: CGFloat
        switch align {
        case .left: left = x
        case .center: left = x - width / 2
        case .right: left = x - width
        }
        context.textMatrix = .identity
        context.textPosition = point(left, y)
        CTLineDraw(line(string, font, color, kern: kern), context)
        return width
    }

    /// The baseline that centres this font's capitals and figures on `y`.
    func baseline(centering font: NSFont, on y: CGFloat) -> CGFloat {
        y - font.capHeight / unit / 2
    }

    /// The largest size up to `size` at which the text fits `width`, shortening the text
    /// with an ellipsis if it does not fit even at `minimum`.
    func fit(
        _ string: String, _ typeface: Typeface, size: CGFloat, minimum: CGFloat, width available: CGFloat,
        kern: CGFloat = 0
    ) -> (text: String, font: NSFont) {
        // Stepped down rather than scaled in one go: system fonts are tracked wider at small
        // sizes, so a line's width does not shrink in proportion to its size.
        var scaled = size
        while scaled > minimum, width(string, font(typeface, scaled), kern: kern) > available {
            scaled = max(minimum, scaled * 0.96)
        }
        let font = font(typeface, scaled)
        var text = string
        while text.count > 1, width(text == string ? text : text + "…", font, kern: kern) > available {
            text.removeLast()
        }
        return (text == string ? text : text.trimmingCharacters(in: .whitespaces) + "…", font)
    }

    // MARK: Seven-segment figures

    /// One figure of a calculator display, in a box with its bottom-left corner at (x, y).
    /// Unlit segments are drawn in `off` when given, as an LCD shows them.
    func segments(
        _ digit: Int?, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, thickness: CGFloat, on: CGColor,
        off: CGColor? = nil
    ) {
        //  top, top-right, bottom-right, bottom, bottom-left, top-left, middle
        let lit: [[Bool]] = [
            [true, true, true, true, true, true, false], [false, true, true, false, false, false, false],
            [true, true, false, true, true, false, true], [true, true, true, true, false, false, true],
            [false, true, true, false, false, true, true], [true, false, true, true, false, true, true],
            [true, false, true, true, true, true, true], [true, true, true, false, false, false, false],
            [true, true, true, true, true, true, true], [true, true, true, true, false, true, true],
        ]
        let pattern = digit.map { lit[$0 % 10] } ?? Array(repeating: false, count: 7)
        let half = thickness / 2
        let gap = thickness * 0.14
        let middle = y + height / 2
        let spans: [(CGPoint, CGPoint)] = [
            (CGPoint(x: x + half + gap, y: y + height - half), CGPoint(x: x + width - half - gap, y: y + height - half)),
            (CGPoint(x: x + width - half, y: middle + gap), CGPoint(x: x + width - half, y: y + height - half - gap)),
            (CGPoint(x: x + width - half, y: y + half + gap), CGPoint(x: x + width - half, y: middle - gap)),
            (CGPoint(x: x + half + gap, y: y + half), CGPoint(x: x + width - half - gap, y: y + half)),
            (CGPoint(x: x + half, y: y + half + gap), CGPoint(x: x + half, y: middle - gap)),
            (CGPoint(x: x + half, y: middle + gap), CGPoint(x: x + half, y: y + height - half - gap)),
            (CGPoint(x: x + half + gap, y: middle), CGPoint(x: x + width - half - gap, y: middle)),
        ]
        for (index, span) in spans.enumerated() {
            guard let color = pattern[index] ? on : off else { continue }
            let (a, b) = span
            let path = CGMutablePath()
            if a.y == b.y {
                // A flat bar with pointed ends.
                path.addLines(between: [
                    point(a.x, a.y), point(a.x + half, a.y + half), point(b.x - half, b.y + half), point(b.x, b.y),
                    point(b.x - half, b.y - half), point(a.x + half, a.y - half),
                ])
            } else {
                path.addLines(between: [
                    point(a.x, a.y), point(a.x + half, a.y + half), point(b.x + half, b.y - half), point(b.x, b.y),
                    point(b.x - half, b.y - half), point(a.x - half, a.y + half),
                ])
            }
            path.closeSubpath()
            context.addPath(path)
            context.setFillColor(color)
            context.fillPath()
        }
    }
}

/// Colours for faces, which choose their own rather than following the system's.
enum Ink {
    static func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }

    static func white(_ alpha: CGFloat) -> CGColor { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha) }
    static func black(_ alpha: CGFloat) -> CGColor { CGColor(srgbRed: 0, green: 0, blue: 0, alpha: alpha) }
}

/// A view that shows one face. The Dock tile and every tile in the gallery are one of these.
final class ClockFaceView: NSView {
    private(set) var face: WatchFace = WatchFaces.fallback
    private(set) var reading = ClockReading(hour: 10, minute: 9, second: 36)
    private(set) var label = ""
    private(set) var uses24Hour = false
    /// True while the tile has glass behind it, the Dock's or its own.
    var isOnGlass = false {
        didSet { if isOnGlass != oldValue { needsDisplay = true } }
    }

    /// Takes the newest state, and redraws only if the face would look any different:
    /// a face without a second hand is left alone until the minute changes.
    func show(_ face: WatchFace, reading: ClockReading, label: String, uses24Hour: Bool) {
        var previous = self.reading
        if !face.showsSeconds { previous.second = reading.second }
        let isChanged =
            face.id != self.face.id || previous != reading || label != self.label || uses24Hour != self.uses24Hour
        self.face = face
        self.reading = reading
        self.label = label
        self.uses24Hour = uses24Hour
        if isChanged { needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let input = FaceInput(
            reading: reading, label: label, uses24Hour: uses24Hour, isDark: isDark, isOnGlass: isOnGlass)
        context.saveGState()
        face.draw(FaceCanvas(context: context, rect: bounds, input: input))
        context.restoreGState()
    }

    // The layer keeps its last drawing until told otherwise, so a new size or a change
    // between light and dark has to ask for a fresh one.

    override func setFrameSize(_ newSize: NSSize) {
        let isChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if isChanged { needsDisplay = true }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityLabel() -> String? { "Clock, \(label)" }
    override func accessibilityValue() -> Any? {
        let hour = reading.hourText(uses24Hour: uses24Hour)
        return uses24Hour ? "\(hour):\(reading.minuteText)" : "\(hour):\(reading.minuteText) \(reading.period)"
    }
}
