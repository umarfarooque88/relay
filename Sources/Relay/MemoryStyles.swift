import AppKit
import MemoryKit

/// One way of drawing the memory bar, as a watch face is one way of drawing the clock.
struct MemoryStyle: Identifiable, Sendable {
    let id: String
    let name: String
    /// Where the look comes from, shown under its name in the gallery.
    let style: String
    /// Whether it has no ground of its own and needs glass behind it.
    let isClear: Bool
    let draw: @Sendable (MemoryCanvas) -> Void
    /// Whether its ground is dark, so that what is written on it beneath the bar should be
    /// light; nil for a ground that follows the appearance around it.
    var groundIsDark: Bool?
}

/// The drawing surface handed to a memory style: the reading, its history, and a pen.
struct MemoryCanvas {
    /// The checks bar's canvas, for its pen: the same bar 48 units tall, the same type,
    /// shapes and colours. What it knows of checks is not used here.
    let pen: ChecksCanvas
    let snapshot: MemorySnapshot?
    let history: PressureHistory

    init(
        context: CGContext, rect: CGRect, snapshot: MemorySnapshot?, history: PressureHistory, isDark: Bool,
        isOnDock: Bool, area: CGRect? = nil
    ) {
        pen = ChecksCanvas(
            context: context, rect: rect, content: ChecksBarContent(note: "", symbol: ""), isDark: isDark,
            isOnDock: isOnDock, area: area)
        self.snapshot = snapshot
        self.history = history
    }

    var width: CGFloat { pen.width }
    /// From 0 to 1.
    var pressure: Double { min(max(snapshot?.pressure ?? 0, 0), 1) }
    /// "28", or a dash before the first reading.
    var figure: String { snapshot.map { "\(Int(($0.pressure * 100).rounded()))" } ?? "–" }
    var level: PressureLevel { snapshot?.level ?? .normal }
    /// Green, amber or red, as the pressure is normal, a warning or critical.
    var tint: NSColor { level.nsColor }
    /// "24.70 GB"
    var used: String { snapshot.map { MemoryFormat.string($0.used) } ?? "" }

    /// The last `count` readings, oldest first, each from 0 to 1. With fewer than that
    /// on record, the earliest stands in for what came before it.
    func samples(_ count: Int) -> [Double] {
        let values = history.points.map { min(max($0.value, 0), 1) }
        guard let first = values.first else { return Array(repeating: pressure, count: count) }
        return Array(repeating: first, count: max(0, count - values.count)) + values.suffix(count)
    }

    /// The same readings drawn to be looked at: part how high the pressure is, and part
    /// how it has moved lately, which on its true scale would hardly show. Pressure that
    /// is high still stands tall, and pressure that is steady still lies flat.
    func lively(_ count: Int) -> [Double] {
        let values = samples(count)
        guard let low = values.min(), let high = values.max(), high - low > 0.004 else { return values }
        return values.map { 0.5 * $0 + 0.5 * ($0 - low) / (high - low) * min(1, 0.35 + pressure) }
    }

    /// Fills whatever is clipped with colours running between two points, in units.
    func gradient(_ colors: [NSColor], from start: CGPoint, to end: CGPoint) {
        pen.gradient(colors, from: start, to: end)
    }

    /// The history as a smooth line from `left` to `right`, a reading of 0 at `low` and
    /// of 1 at `high`.
    func line(_ values: [Double], left: CGFloat, right: CGFloat, low: CGFloat, high: CGFloat) -> CGMutablePath {
        let path = CGMutablePath()
        guard values.count > 1 else { return path }
        let step = (right - left) / CGFloat(values.count - 1)
        func point(_ index: Int) -> CGPoint { pen.point(left + CGFloat(index) * step, low + CGFloat(values[index]) * (high - low)) }
        path.move(to: point(0))
        for index in 1..<values.count {
            let (from, to) = (point(index - 1), point(index))
            let middle = (from.x + to.x) / 2
            path.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
        }
        return path
    }
}

enum MemoryStyles {
    static let all: [MemoryStyle] = [
        // Relay's own bar is drawn by the view itself, as it always was.
        MemoryStyle(id: "relay", name: "Relay", style: "Liquid Glass", isClear: true, draw: { _ in }),
        MemoryStyle(id: "aurora", name: "Aurora", style: "Northern lights", isClear: false, draw: Atmospheres.aurora, groundIsDark: true),
        MemoryStyle(id: "tide", name: "Tide", style: "Open sea", isClear: false, draw: Atmospheres.tide, groundIsDark: true),
        MemoryStyle(id: "dusk", name: "Dusk", style: "Hills at nightfall", isClear: false, draw: Atmospheres.dusk, groundIsDark: true),
        MemoryStyle(id: "meter", name: "Panel Meter", style: "Moving-coil meter", isClear: false, draw: Instruments.panelMeter, groundIsDark: false),
        MemoryStyle(id: "display", name: "Display", style: "Liquid-crystal display", isClear: false, draw: Instruments.memoryDisplay, groundIsDark: false),
    ]

    static var fallback: MemoryStyle { all[0] }

    static func style(id: String) -> MemoryStyle {
        all.first { $0.id == id } ?? fallback
    }
}
