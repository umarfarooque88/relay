import AppKit
import ClockKit

/// Draws every face into one image (`Relay --render-faces <png>`), large and at Dock size
/// on a dark and a light Dock, for judging them without the screen.
///
/// `--time 21:05:07` sets the time shown, `--label Tokyo` the caption, `--24h` the 24-hour
/// clock, and `--face <id>` draws that one face alone, `--size` points across.
enum FaceSheet {
    private static let scale: CGFloat = 2

    static func write(to path: String) -> Bool {
        var reading = ClockReading(hour: 10, minute: 9, second: 36, weekday: 3, day: 24)
        if let time = value(after: "--time") {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            if parts.count >= 2 {
                reading.hour = parts[0]
                reading.minute = parts[1]
                reading.second = parts.count > 2 ? parts[2] : 0
            }
        }
        let label = value(after: "--label") ?? "Cupertino"
        let uses24Hour = CommandLine.arguments.contains("--24h")
        func input(isDark: Bool, isOnGlass: Bool) -> FaceInput {
            FaceInput(reading: reading, label: label, uses24Hour: uses24Hour, isDark: isDark, isOnGlass: isOnGlass)
        }

        if let id = value(after: "--face") {
            let side = value(after: "--size").flatMap { Double($0) }.map { CGFloat($0) } ?? 240
            let margin = side / 6
            let isLight = CommandLine.arguments.contains("--light")
            return render(size: CGSize(width: side + 2 * margin, height: side + 2 * margin), to: path) { context in
                context.setFillColor(Ink.hex(isLight ? 0xC9CCD1 : 0x2A2B2E))
                context.fill(CGRect(x: 0, y: 0, width: side + 2 * margin, height: side + 2 * margin))
                draw(
                    WatchFaces.face(id: id), in: CGRect(x: margin, y: margin, width: side, height: side),
                    input(isDark: !isLight, isOnGlass: true), context)
            }
        }

        let faces = WatchFaces.all
        let columns = 8
        let large: CGFloat = 124
        let gutter: CGFloat = 24
        let caption: CGFloat = 46
        let small: CGFloat = 53
        let stripHeight = small + 28
        let rows = (faces.count + columns - 1) / columns
        let width = CGFloat(columns) * large + CGFloat(columns + 1) * gutter
        let height = gutter + CGFloat(rows) * (large + caption) + gutter + 2 * stripHeight + 16 + gutter

        return render(size: CGSize(width: width, height: height), to: path) { context in
            context.setFillColor(Ink.hex(0x1D1E21))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))

            for (index, face) in faces.enumerated() {
                let column = CGFloat(index % columns)
                let row = CGFloat(index / columns)
                let x = gutter + column * (large + gutter)
                let y = height - gutter - large - row * (large + caption)
                draw(face, in: CGRect(x: x, y: y, width: large, height: large), input(isDark: true, isOnGlass: false), context)
                write(face.name, at: CGPoint(x: x, y: y - 16), size: 11, weight: .semibold, alpha: 0.9)
                write(face.style, at: CGPoint(x: x, y: y - 30), size: 10, weight: .regular, alpha: 0.5)
            }

            // Two Docks: dark, then light.
            let stripWidth = CGFloat(faces.count) * small + CGFloat(faces.count - 1) * 10 + 28
            for (index, isDark) in [true, false].enumerated() {
                let y = gutter + CGFloat(1 - index) * (stripHeight + 16)
                let strip = CGRect(x: (width - stripWidth) / 2, y: y, width: stripWidth, height: stripHeight)
                context.addPath(CGPath(roundedRect: strip, cornerWidth: 22, cornerHeight: 22, transform: nil))
                context.setFillColor(Ink.hex(isDark ? 0x3A3B40 : 0xD8DADF))
                context.fillPath()
                for (position, face) in faces.enumerated() {
                    let tile = CGRect(
                        x: strip.minX + 14 + CGFloat(position) * (small + 10), y: strip.minY + 14, width: small,
                        height: small)
                    draw(face, in: tile, input(isDark: isDark, isOnGlass: true), context)
                }
            }
        }
    }

    private static func draw(_ face: WatchFace, in rect: CGRect, _ input: FaceInput, _ context: CGContext) {
        context.saveGState()
        face.draw(FaceCanvas(context: context, rect: rect, input: input))
        context.restoreGState()
    }

    private static func write(_ text: String, at point: CGPoint, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat) {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight),
                .foregroundColor: NSColor(white: 1, alpha: alpha),
            ]
        ).draw(at: point)
    }

    private static func value(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private static func render(size: CGSize, to path: String, _ body: (CGContext) -> Void) -> Bool {
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return false }
        bitmap.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        body(context.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
