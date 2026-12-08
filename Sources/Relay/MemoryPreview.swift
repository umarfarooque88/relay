import AppKit
import MemoryKit

/// Renders the memory bar in every style to one image (`Relay --render-memory <png>`):
/// a column each for normal pressure, a warning and critical, over an invented history.
/// `--light` shows them in light appearance.
@MainActor
enum MemorySheet {
    static func write(to path: String) -> Bool {
        let isLight = CommandLine.arguments.contains("--light")
        guard let reading = MemorySampler().sample() else { return false }
        let cases: [(PressureLevel, Double, Double)] = [(.normal, 0.22, 0.4), (.warning, 0.5, 0.72), (.critical, 0.78, 0.96)]
        let bar = NSSize(width: 176, height: 48)
        let gap: CGFloat = 16
        let scale: CGFloat = 3
        let canvas = NSSize(
            width: CGFloat(cases.count) * (bar.width + gap) + gap,
            height: CGFloat(MemoryStyles.all.count) * (bar.height + gap) + gap)
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(canvas.width * scale), pixelsHigh: Int(canvas.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return false }
        bitmap.size = canvas
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return false }
        let appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        // The Dock's glass, near enough: the clear styles are drawn straight onto it.
        NSColor(white: isLight ? 0.8 : 0.16, alpha: 1).setFill()
        NSRect(origin: .zero, size: canvas).fill()
        appearance?.performAsCurrentDrawingAppearance {
            for (column, (level, low, high)) in cases.enumerated() {
                var history = PressureHistory(capacity: MemoryModel.historyLength)
                for index in 0..<MemoryModel.historyLength {
                    let t = Double(index)
                    let wave = 0.5 + 0.3 * sin(t / 19) + 0.14 * sin(t / 5.1) + 0.06 * sin(t / 1.7)
                    history.append(.init(value: low + (high - low) * wave, level: level))
                }
                var snapshot = reading
                snapshot.pressure = history.points.last?.value ?? low
                snapshot.level = level
                for (row, style) in MemoryStyles.all.enumerated() {
                    let view = BarContentView(frame: NSRect(origin: .zero, size: bar))
                    view.appearance = appearance
                    view.isOnDock = true
                    view.style = style
                    view.snapshot = snapshot
                    view.history = history
                    context.cgContext.saveGState()
                    context.cgContext.translateBy(
                        x: gap + CGFloat(column) * (bar.width + gap),
                        y: canvas.height - CGFloat(row + 1) * (bar.height + gap))
                    view.draw(view.bounds)
                    context.cgContext.restoreGState()
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
