import AppKit
import MemoryKit
import PRKit

// The atmospheres: the styles that are a scene. A dark sky or a deep sea, and in it one
// lit shape that is the reading itself - the last minute and a half of memory pressure as
// a curtain of light, a swell, a line of hills. The colour is all in that one shape; the
// rest stays dark and quiet so that the figures read.

enum Atmospheres {
    private static let sides: CGFloat = 11

    private static func rgb(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }

    /// A few faint stars, always the same ones.
    private static func stars(_ pen: ChecksCanvas) {
        for (x, y, size) in [(24.0, 40.0, 0.7), (61, 36, 0.5), (97, 42, 0.8), (128, 34, 0.5), (151, 40, 0.6), (83, 31, 0.4)] {
            pen.fill(pen.box(x / 176 * pen.width, y, size, size), NSColor(white: 1, alpha: 0.5), radius: size / 2)
        }
    }

    /// The reading, top right, and what it is a reading of, top left.
    private static func legend(_ c: MemoryCanvas, _ title: String = "Memory") {
        let pen = c.pen
        let sign = pen.text("%", pen.rounded(10.5), NSColor(white: 1, alpha: 0.7), x: c.width - sides, y: 31, align: .right)
        pen.text(c.figure, pen.rounded(17, .bold), .white, x: c.width - sides - sign - 0.5, y: 31, align: .right, kern: -0.3)
        pen.text(title, pen.system(10.5), NSColor(white: 1, alpha: 0.72), x: sides, y: 31)
    }

    /// Everything beneath a line, as a closed shape down to the foot of the bar.
    private static func beneath(_ line: CGPath, _ pen: ChecksCanvas) -> CGPath {
        let shape = line.mutableCopy() ?? CGMutablePath()
        shape.addLine(to: pen.point(pen.width, pen.floor))
        shape.addLine(to: pen.point(0, pen.floor))
        shape.closeSubpath()
        return shape
    }

    /// The colours a scene's light takes as the pressure goes from normal to critical.
    private static func light(_ level: PressureLevel, normal: [UInt32]) -> [NSColor] {
        switch level {
        case .warning: [0xFFD23F, 0xFF9F1C, 0xFF5F6D].map { rgb($0) }
        case .critical: [0xFF5F6D, 0xFF2E63, 0xB5179E].map { rgb($0) }
        default: normal.map { rgb($0) }
        }
    }

    // MARK: Aurora (memory)

    /// The last minute and a half as a curtain of light over a night sky: the history is
    /// the curtain's edge, and the colours run through it from end to end.
    static func aurora(_ c: MemoryCanvas) {
        let pen = c.pen
        pen.ground(rgb(0x0C1230), rgb(0x04050F))
        stars(pen)
        let edge = c.line(c.lively(64), left: 0, right: c.width, low: 6, high: 30)
        let colours = light(c.level, normal: [0x1DE9C3, 0x4F8CFF, 0x9B5CFF, 0xFF5FA8])
        pen.context.saveGState()
        pen.context.addPath(beneath(edge, pen))
        pen.context.clip()
        c.gradient(colours.map { $0.withAlphaComponent(0.78) }, from: CGPoint(x: 0, y: 0), to: CGPoint(x: c.width, y: 0))
        c.gradient([rgb(0x04050F, 0), rgb(0x04050F, 0.82)], from: CGPoint(x: 0, y: 24), to: CGPoint(x: 0, y: 0))
        pen.context.restoreGState()
        // Its edge, glowing.
        pen.context.saveGState()
        pen.context.addPath(edge.copy(strokingWithWidth: 1.5 * pen.unit, lineCap: .round, lineJoin: .round, miterLimit: 2))
        pen.context.clip()
        pen.context.setShadow(offset: .zero, blur: 5 * pen.unit, color: colours[1].cgColor)
        c.gradient(colours.map { $0.blended(withFraction: 0.45, of: .white) ?? $0 }, from: CGPoint(x: 0, y: 0), to: CGPoint(x: c.width, y: 0))
        pen.context.restoreGState()
        BarContentView.drawEdgeLight(in: pen.context, bounds: pen.full)
        legend(c)
    }

    // MARK: Tide (memory)

    /// The same history as the sea: a far swell and a near one, the near one lit along its
    /// crest where the light catches the foam.
    static func tide(_ c: MemoryCanvas) {
        let pen = c.pen
        pen.ground(rgb(0x071C33), rgb(0x020A14))
        let all = c.lively(73)
        let values = Array(all.suffix(64))
        let colours = light(c.level, normal: [0x14D9C5, 0x1F9CFF, 0x2F5BFF])
        // The far swell: the same water a moment earlier, lower and dimmer.
        let far = c.line(all.prefix(64).map { $0 * 0.82 + 0.16 }, left: 0, right: c.width, low: 6, high: 30)
        pen.context.saveGState()
        pen.context.addPath(beneath(far, pen))
        pen.context.clip()
        c.gradient(colours.map { $0.withAlphaComponent(0.32) }, from: CGPoint(x: c.width, y: 0), to: CGPoint(x: 0, y: 0))
        pen.context.restoreGState()
        // The near one: deep at the foot, bright towards the crest.
        let near = c.line(values, left: 0, right: c.width, low: 5, high: 27)
        pen.context.saveGState()
        pen.context.addPath(beneath(near, pen))
        pen.context.clip()
        c.gradient(colours.map { $0.withAlphaComponent(0.85) }, from: CGPoint(x: 0, y: 0), to: CGPoint(x: c.width, y: 0))
        c.gradient([rgb(0x020A14, 0), rgb(0x020A14, 0.88)], from: CGPoint(x: 0, y: 22), to: CGPoint(x: 0, y: 0))
        pen.context.restoreGState()
        // The foam along its crest.
        pen.context.saveGState()
        pen.context.setShadow(offset: .zero, blur: 3.5 * pen.unit, color: NSColor(white: 1, alpha: 0.7).cgColor)
        pen.context.addPath(near)
        pen.context.setStrokeColor(NSColor(white: 1, alpha: 0.92).cgColor)
        pen.context.setLineWidth(1.1 * pen.unit)
        pen.context.setLineCap(.round)
        pen.context.strokePath()
        pen.context.restoreGState()
        BarContentView.drawEdgeLight(in: pen.context, bounds: pen.full)
        legend(c)
    }

    // MARK: Dusk (memory)

    /// The history as a line of hills against the last of the light: the sky carries the
    /// colour, and the land in front of it is dark.
    static func dusk(_ c: MemoryCanvas) {
        let pen = c.pen
        let sky = light(c.level, normal: [0x1B1F5C, 0x6A3FA0, 0xF2709C, 0xFFC38B])
        // Night overhead, the light low on the horizon.
        pen.ground(rgb(0x070A22), rgb(0x070A22))
        pen.context.saveGState()
        pen.context.addPath(pen.shape)
        pen.context.clip()
        // The glow keeps below the lettering: dark down to there, then deepening colour
        // to its brightest where the land meets it.
        c.gradient(
            [rgb(0x070A22), (sky[0].blended(withFraction: 0.5, of: rgb(0x070A22)) ?? sky[0])] + Array(sky.dropFirst()),
            from: CGPoint(x: 0, y: 31), to: CGPoint(x: 0, y: 11))
        pen.context.restoreGState()
        stars(pen)
        let all = c.lively(75)
        let values = Array(all.suffix(64))
        // The far range, hazed by the light behind it: the same land a little earlier.
        let far = c.line(all.prefix(64).map { $0 * 0.7 + 0.12 }, left: 0, right: c.width, low: 5, high: 23)
        pen.context.addPath(beneath(far, pen))
        pen.context.setFillColor((sky[1].blended(withFraction: 0.62, of: rgb(0x0A0C22)) ?? sky[1]).cgColor)
        pen.context.fillPath()
        // The near one, dark, with the light just catching its ridge.
        let near = c.line(values, left: 0, right: c.width, low: 3, high: 19)
        pen.context.addPath(beneath(near, pen))
        pen.context.setFillColor(rgb(0x07081A).cgColor)
        pen.context.fillPath()
        pen.context.addPath(near)
        pen.context.setStrokeColor((sky.last ?? .white).withAlphaComponent(0.85).cgColor)
        pen.context.setLineWidth(0.8 * pen.unit)
        pen.context.setLineCap(.round)
        pen.context.strokePath()
        BarContentView.drawEdgeLight(in: pen.context, bounds: pen.full)
        legend(c)
    }

    // MARK: Checks

    /// The top line of a checks scene: the caption and the time, in white.
    private static func heading(_ c: ChecksCanvas) {
        var right = c.width - sides
        if c.hasChecks {
            right -= c.text(c.content.figure, c.rounded(17, .bold), .white, x: right, y: 31, align: .right, kern: -0.2) + 5
        }
        let font = c.system(10.5)
        c.text(c.hasChecks ? c.caption(font, fitting: right - sides) : "Checks", font, NSColor(white: 1, alpha: 0.78), x: sides, y: 31)
    }

    /// A beam of light across a night sky, as long as the checks are far along, with the
    /// glow of it rising above. The twin of the memory bar's Aurora.
    static func beam(_ c: ChecksCanvas) {
        c.ground(rgb(0x0C1230), rgb(0x04050F))
        stars(c)
        BarContentView.drawEdgeLight(in: c.context, bounds: c.full)
        heading(c)
        guard c.hasChecks else {
            let font = c.system(10, .regular)
            c.text(c.note(font, room: c.width - 2 * sides), font, NSColor(white: 1, alpha: 0.45), x: sides, y: 10)
            return
        }
        let colours: [NSColor] =
            switch c.content.state {
            case .passed: [rgb(0x1DE9C3), rgb(0x4FFFB0), rgb(0xB8FF7A)]
            case .failed: [rgb(0xFF7A59), rgb(0xFF2E63), rgb(0xB5179E)]
            default: [rgb(0x1DE9C3), rgb(0x4F8CFF), rgb(0x9B5CFF), rgb(0xFF5FA8)]
            }
        let span = c.width - 2 * sides
        let reach = c.content.state == .running ? max(0.03, c.content.progress) : 1
        let whole = (from: CGPoint(x: sides, y: 0), to: CGPoint(x: c.width - sides, y: 0))
        c.fill(c.box(sides, 8, span, 3.4), NSColor(white: 1, alpha: 0.1), radius: 1.7)
        c.context.saveGState()
        c.context.clip(to: c.box(sides, 0, span * reach, 30))
        // Its glow, rising and thinning away to nothing: the colours are laid down and
        // then worn through from the top, so the sky behind shows as it is.
        c.context.saveGState()
        c.context.clip(to: c.box(sides, 10, span, 18))
        c.context.beginTransparencyLayer(auxiliaryInfo: nil)
        c.gradient(colours, from: whole.from, to: whole.to)
        c.context.setBlendMode(.destinationIn)
        c.gradient([NSColor(white: 0, alpha: 0.6), NSColor(white: 0, alpha: 0.16), NSColor(white: 0, alpha: 0)], from: CGPoint(x: 0, y: 10), to: CGPoint(x: 0, y: 28))
        c.context.endTransparencyLayer()
        c.context.restoreGState()
        c.context.addPath(CGPath(roundedRect: c.box(sides, 8, span, 3.4), cornerWidth: 1.7 * c.unit, cornerHeight: 1.7 * c.unit, transform: nil))
        c.context.clip()
        c.gradient(colours, from: whole.from, to: whole.to)
        c.context.restoreGState()
        // Where a check failed, the beam is broken.
        for (index, state) in c.content.segments.enumerated() where state == .failed && c.content.state == .running {
            let x = sides + span * (CGFloat(index) + 0.5) / CGFloat(c.content.segments.count)
            c.fill(c.box(x - 0.9, 6.6, 1.8, 6.2), rgb(0xFF453A), radius: 0.9)
        }
    }

    /// Day breaking: the sun comes up as the checks pass and the sky goes from night to
    /// morning. It is full day when they have passed, and a red dusk when one has failed.
    static func horizon(_ c: ChecksCanvas) {
        let progress = c.hasChecks ? CGFloat(c.content.state == .running ? c.content.progress : 1) : 0
        func blend(_ from: UInt32, _ to: UInt32) -> NSColor { rgb(from).blended(withFraction: progress, of: rgb(to)) ?? rgb(to) }
        let failed = c.content.state == .failed
        c.ground(failed ? rgb(0x2A0E24) : blend(0x070B24, 0x3F9BFF), failed ? rgb(0xC8443C) : blend(0x2A1A52, 0xFFD08A))
        // The sun, on its way up from the left; low and red if the day went badly.
        let span = c.width - 2 * sides
        let sun = CGPoint(x: sides + span * (failed ? 0.82 : 0.12 + 0.76 * progress), y: failed ? 11 : 6 + 17 * sin(.pi / 2 * progress))
        let sunColour = failed ? rgb(0xFF6B4A) : rgb(0xFFE9A8)
        if c.hasChecks {
            c.context.saveGState()
            c.context.setShadow(offset: .zero, blur: 9 * c.unit, color: sunColour.withAlphaComponent(0.9).cgColor)
            c.fill(c.box(sun.x - 5.5, sun.y - 5.5, 11, 11), sunColour, radius: 5.5)
            c.context.restoreGState()
        }
        // The land it rises over: two ranges of hills.
        func hills(_ heights: [CGFloat], _ colour: NSColor) {
            let path = CGMutablePath()
            path.move(to: c.point(0, c.floor))
            let step = c.width / CGFloat(heights.count - 1)
            path.addLine(to: c.point(0, heights[0]))
            for index in 1..<heights.count {
                let (from, to) = (c.point(CGFloat(index - 1) * step, heights[index - 1]), c.point(CGFloat(index) * step, heights[index]))
                let middle = (from.x + to.x) / 2
                path.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
            }
            path.addLine(to: c.point(c.width, c.floor))
            path.closeSubpath()
            c.context.addPath(path)
            c.context.setFillColor(colour.cgColor)
            c.context.fillPath()
        }
        hills([9, 12.5, 8.5, 13, 9.5, 11.5, 8], failed ? rgb(0x4A1626) : blend(0x14183C, 0x3E7A63))
        hills([5.5, 7, 4.5, 8, 5, 7.5, 6], failed ? rgb(0x26091A) : blend(0x0A0D24, 0x275546))
        BarContentView.drawEdgeLight(in: c.context, bounds: c.full)
        c.context.setShadow(offset: CGSize(width: 0, height: -0.5 * c.unit), blur: 2.5 * c.unit, color: NSColor(white: 0, alpha: 0.45).cgColor)
        heading(c)
        if !c.hasChecks {
            let font = c.system(10, .regular)
            c.text(c.note(font, room: c.width - 2 * sides), font, NSColor(white: 1, alpha: 0.6), x: sides, y: 20)
        }
    }
}
