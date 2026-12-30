import AppKit
import MemoryKit

/// Renders the memory bar in every style to one image (`Relay --render-memory <png>`):
/// a pair of columns, memory and processor, for each of the three levels, over invented histories.
/// `--light` shows them in light appearance.
@MainActor
enum MemorySheet {
    static func write(to path: String) -> Bool {
        let isLight = CommandLine.arguments.contains("--light")
        guard let reading = MemorySampler().sample() else { return false }
        let cases: [(PressureLevel, Double, Double)] = [(.normal, 0.22, 0.4), (.warning, 0.5, 0.72), (.critical, 0.78, 0.96)]
        let bar = NSSize(width: 176, height: 48)
        let gap: CGFloat = 16
        let scale: CGFloat = 2
        let canvas = NSSize(
            width: CGFloat(2 * cases.count) * (bar.width + gap) + gap,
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
                var cpuHistory = PressureHistory(capacity: MemoryModel.historyLength)
                var cpu = CPUSnapshot(user: 0, system: 0, load: 4, cores: 10)
                for index in 0..<MemoryModel.historyLength {
                    let t = Double(index)
                    // The last ends flat out, where the figure is widest.
                    let use = [0.34, 0.76, 0.97][column] + 0.1 * sin(t / 9) + 0.05 * sin(t / 2.7)
                    cpu.user = column == 2 && index > 165 ? 1 : min(max(use, 0), 1)
                    cpuHistory.append(.init(value: cpu.usage, level: cpu.level))
                }
                var snapshot = reading
                snapshot.pressure = history.points.last?.value ?? low
                snapshot.level = level
                let pair = [BarReading.memory(snapshot, history), .cpu(cpu, cpuHistory)]
                for (row, style) in MemoryStyles.all.enumerated() { for (side, reading) in pair.enumerated() {
                    let view = BarContentView(frame: NSRect(origin: .zero, size: bar))
                    view.appearance = appearance
                    view.isOnDock = true
                    view.style = style
                    view.reading = reading
                    context.cgContext.saveGState()
                    context.cgContext.translateBy(
                        x: gap + CGFloat(2 * column + side) * (bar.width + gap),
                        y: canvas.height - CGFloat(row + 1) * (bar.height + gap))
                    view.draw(view.bounds)
                    context.cgContext.restoreGState()
                } }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
