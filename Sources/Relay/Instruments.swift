import AppKit
import ClockKit
import MemoryKit
import PRKit

// The instruments: the styles that are drawn as real objects. Each is a thing one could
// pick up - a panel meter, a liquid-crystal display, a plate of lamps - lit from the top
// left, with the bevels, recesses and glass that come with being made of something.
// What sets them apart is how they are built, not what colour they are.

extension ChecksCanvas {
    fileprivate static func rgb(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }

    /// The corner of an opening set in from the edge by `inset`, in units: the outer
    /// corner less the inset, so the rim between them is the same width all the way
    /// round, on the bar and on a widget alike.
    fileprivate func nested(_ inset: CGFloat) -> CGFloat {
        max(2, full.height * WidgetBar.cornerRatio(for: full) / unit - inset)
    }

    fileprivate func rounded(_ box: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: box, cornerWidth: radius * unit, cornerHeight: radius * unit, transform: nil)
    }

    /// The shadow a rim throws into what it surrounds: darkest under the top edge.
    fileprivate func recess(_ path: CGPath, depth: CGFloat = 1.6, darkness: CGFloat = 0.55) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.setShadow(
            offset: CGSize(width: 0, height: -depth * 0.6 * unit), blur: depth * unit,
            color: NSColor(white: 0, alpha: darkness).cgColor)
        // Everything but the opening, so that only its shadow falls inside.
        let around = CGMutablePath()
        around.addRect(path.boundingBoxOfPath.insetBy(dx: -40 * unit, dy: -40 * unit))
        around.addPath(path)
        context.addPath(around)
        context.setFillColor(NSColor.black.cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }

    /// Metal that has been drawn across a belt: fine lines along it, each a little
    /// lighter or darker than the last. The same lines every time it is drawn.
    fileprivate func brush(_ box: CGRect, strength: CGFloat) {
        context.saveGState()
        context.clip(to: box)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        var y = box.minY
        while y < box.maxY {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let roll = CGFloat((seed >> 33) % 1000) / 1000
            let thickness = (0.18 + 0.3 * roll) * unit
            context.setFillColor(NSColor(white: roll > 0.5 ? 1 : 0, alpha: strength * abs(roll - 0.5) * 2).cgColor)
            context.fill(CGRect(x: box.minX, y: y, width: box.width, height: thickness))
            y += thickness
        }
        context.restoreGState()
    }

    /// The light a sheet of glass catches: a soft band across the top that falls away.
    fileprivate func glass(_ path: CGPath, strength: CGFloat = 0.14) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        let box = path.boundingBoxOfPath
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [NSColor(white: 1, alpha: strength).cgColor, NSColor(white: 1, alpha: strength * 0.2).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray,
                locations: [0, 0.42, 0.55])
        else { return context.restoreGState() }
        context.drawLinearGradient(
            gradient, start: CGPoint(x: box.minX, y: box.maxY), end: CGPoint(x: box.minX + box.width * 0.12, y: box.minY), options: [])
        context.restoreGState()
    }

    /// Figures as a segment display shows them, leaning a little as they do. Draws digits
    /// and colons; anything else is a blank place. Returns the width used, in units.
    @discardableResult
    fileprivate func figures(_ text: String, x: CGFloat, y: CGFloat, height: CGFloat, on: NSColor, off: NSColor?) -> CGFloat {
        // The clock faces' canvas draws the segments; it is a square in the middle of the
        // bar, so its measurements are taken from there.
        let face = FaceCanvas(
            context: context, rect: rect,
            input: FaceInput(reading: ClockReading(hour: 0, minute: 0, second: 0), label: "", uses24Hour: false, isDark: isDark, isOnGlass: false))
        let shift = (width - 48) / 2
        let digit = height * 0.52
        var cursor = x
        context.saveGState()
        let foot = point(x, y)
        context.translateBy(x: foot.x, y: foot.y)
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.09, d: 1, tx: 0, ty: 0))
        context.translateBy(x: -foot.x, y: -foot.y)
        for character in text {
            if character == ":" {
                for dot in [0.27, 0.66] {
                    context.setFillColor(on.cgColor)
                    context.fill(box(cursor + height * 0.04, y + height * dot, height * 0.115, height * 0.115))
                }
                cursor += height * 0.26
            } else {
                face.segments(
                    character.wholeNumberValue, x: cursor - shift, y: y, width: digit, height: height,
                    thickness: height * 0.118, on: on.cgColor, off: off?.cgColor)
                cursor += digit + height * 0.14
            }
        }
        context.restoreGState()
        return cursor - x - height * 0.14
    }

    /// A frame of brushed aluminium round an opening, with the bevel its edges catch
    /// light on. Returns the opening, in the drawing's own coordinates.
    fileprivate func frame(light: UInt32, dark: UInt32, inset: CGFloat, radius: CGFloat) -> CGPath {
        ground(Self.rgb(light), Self.rgb(dark))
        brush(full, strength: 0.07)
        // The outer edge: bright above, dark below.
        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.addPath(shape)
        context.setLineWidth(1.6 * unit)
        context.replacePathWithStrokedPath()
        context.clip()
        gradient([NSColor(white: 1, alpha: 0.55), NSColor(white: 1, alpha: 0.05), NSColor(white: 0, alpha: 0.35)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))
        context.restoreGState()
        let opening = rounded(box(inset, floor + inset, width - 2 * inset, span - 2 * inset), nested(inset))
        // The lip of the opening: dark above, bright below, the other way about.
        context.saveGState()
        context.addPath(opening.copy(strokingWithWidth: 1.2 * unit, lineCap: .butt, lineJoin: .round, miterLimit: 2))
        context.clip()
        gradient([NSColor(white: 0, alpha: 0.5), NSColor(white: 0, alpha: 0.12), NSColor(white: 1, alpha: 0.6)], from: CGPoint(x: 0, y: 48 - inset), to: CGPoint(x: 0, y: floor + inset))
        context.restoreGState()
        return opening
    }

    /// A liquid-crystal display behind its frame: the grey-green of the glass, the shadow
    /// the frame throws on it, and the ink the segments are made of.
    fileprivate func display() -> (ink: NSColor, ghost: NSColor) {
        let opening = frame(light: 0xD3D5D8, dark: 0xA4A7AC, inset: 4, radius: 5.5)
        context.saveGState()
        context.addPath(opening)
        context.clip()
        gradient([Self.rgb(0xBCC7AE), Self.rgb(0xA9B59A)], from: CGPoint(x: 0, y: 44), to: CGPoint(x: 0, y: 4))
        context.restoreGState()
        recess(opening, depth: 2.2, darkness: 0.5)
        glass(opening, strength: 0.16)
        let ink = Self.rgb(0x1A2317)
        return (ink, ink.withAlphaComponent(0.06))
    }

    /// A word on a display that is either showing or not: where it is not, its ghost is.
    fileprivate func annunciator(_ word: String, isOn: Bool, ink: NSColor, x: CGFloat, y: CGFloat, align: Align = .left) -> CGFloat {
        text(word, system(5.4, .heavy), isOn ? ink : ink.withAlphaComponent(0.11), x: x, y: y, align: align, kern: 0.35)
    }
}

enum Instruments {
    private static func rgb(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor { ChecksCanvas.rgb(value, alpha) }

    // MARK: Panel meter (memory)

    /// A moving-coil panel meter, the kind a tape deck has: a printed card behind glass,
    /// a needle that swings across it from a pivot below, and a red band where the scale
    /// runs out. The pressure is where the needle points.
    static func panelMeter(_ c: MemoryCanvas) {
        let pen = c.pen
        // The case: black moulded plastic, bright along its top edge.
        pen.ground(rgb(0x2E2E31), rgb(0x0F0F10))
        pen.context.saveGState()
        pen.context.addPath(pen.shape)
        pen.context.setLineWidth(1.6 * pen.unit)
        pen.context.replacePathWithStrokedPath()
        pen.context.clip()
        pen.gradient([NSColor(white: 1, alpha: 0.28), NSColor(white: 1, alpha: 0.02), NSColor(white: 0, alpha: 0.4)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))
        pen.context.restoreGState()

        // The card: warm, a little brighter where the lamp behind it is.
        let inset: CGFloat = 3.6
        let window = pen.rounded(pen.box(inset, pen.floor + inset, c.width - 2 * inset, pen.span - 2 * inset), pen.nested(inset))
        pen.context.saveGState()
        pen.context.addPath(window)
        pen.context.clip()
        pen.gradient([rgb(0xF4EDD8), rgb(0xE3D8BA)], from: CGPoint(x: 0, y: 44), to: CGPoint(x: 0, y: 4))
        let centre = pen.point(c.width / 2, 20)
        if let lamp = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [NSColor(white: 1, alpha: 0.5).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray, locations: nil)
        {
            pen.context.drawRadialGradient(lamp, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: 70 * pen.unit, options: [])
        }

        // The scale is part of a wide circle whose centre is well below the meter, so it
        // sweeps the whole width as a shallow arc.
        let pivot = CGPoint(x: c.width / 2, y: -92)
        let radius: CGFloat = 122
        let spread = 35.0 * CGFloat.pi / 180
        func angle(_ share: CGFloat) -> CGFloat { -spread + 2 * spread * share }
        func on(_ share: CGFloat, _ distance: CGFloat) -> CGPoint {
            pen.point(pivot.x + distance * sin(angle(share)), pivot.y + distance * cos(angle(share)))
        }
        func arc(from: CGFloat, to: CGFloat, at distance: CGFloat, width: CGFloat, _ colour: NSColor) {
            let centre = pen.point(pivot.x, pivot.y)
            pen.context.addArc(
                center: centre, radius: distance * pen.unit, startAngle: .pi / 2 - angle(from), endAngle: .pi / 2 - angle(to),
                clockwise: true)
            pen.context.setStrokeColor(colour.cgColor)
            pen.context.setLineWidth(width * pen.unit)
            pen.context.setLineCap(.butt)
            pen.context.strokePath()
        }
        let ink = rgb(0x1C1A17)
        let red = rgb(0xC0392B)
        arc(from: 0, to: 0.8, at: radius, width: 0.7, ink)
        arc(from: 0.8, to: 1, at: radius - 1.1, width: 2.9, red)
        for step in 0...20 {
            let share = CGFloat(step) / 20
            let isMajor = step % 5 == 0
            pen.context.move(to: on(share, radius))
            pen.context.addLine(to: on(share, radius + (isMajor ? 4.2 : 2.3)))
            pen.context.setStrokeColor((share > 0.8 ? red : ink).cgColor)
            pen.context.setLineWidth((isMajor ? 0.95 : 0.5) * pen.unit)
            pen.context.strokePath()
        }
        // Its figures, upright above the marks they belong to.
        let figureFont = pen.system(6.4, .semibold)
        for (share, figure) in [(0.0, "0"), (0.25, "25"), (0.5, "50"), (0.75, "75"), (1.0, "100")] {
            let place = on(min(max(share, 0.035), 0.965), radius + 9)
            let local = CGPoint(x: (place.x - pen.rect.minX) / pen.unit, y: (place.y - pen.rect.minY) / pen.unit)
            pen.text(figure, figureFont, share > 0.8 ? red : ink, x: local.x, y: local.y - 2.2, align: .center)
        }
        // What it measures, printed small beneath the arc as on any meter.
        pen.text(c.reading.title == "CPU" ? "CPU usage" : "memory pressure", pen.system(5.2, .medium), ink.withAlphaComponent(0.62), x: c.width / 2, y: 13.4, align: .center, kern: 0.2)
        pen.text("%", pen.system(8.5, .bold), ink.withAlphaComponent(0.85), x: c.width / 2, y: 20.6, align: .center)

        // The needle, and the shadow it throws on the card a little way behind it.
        let share = CGFloat(c.pressure)
        func needle(_ colour: NSColor, dx: CGFloat, dy: CGFloat) {
            let tip = on(share, radius + 3.2)
            let root = on(share, radius - 34)
            pen.context.move(to: CGPoint(x: root.x + dx * pen.unit, y: root.y + dy * pen.unit))
            pen.context.addLine(to: CGPoint(x: tip.x + dx * pen.unit, y: tip.y + dy * pen.unit))
            pen.context.setStrokeColor(colour.cgColor)
            pen.context.setLineWidth(0.85 * pen.unit)
            pen.context.setLineCap(.round)
            pen.context.strokePath()
        }
        needle(NSColor(white: 0, alpha: 0.2), dx: 1.1, dy: -1.3)
        needle(rgb(0x111111), dx: 0, dy: 0)

        // The cover over the movement, at the foot of the card. On a widget the card runs
        // on below the scale, and the movement is out of sight beneath what is written there.
        if pen.area == nil {
            let cover = pen.box(c.width / 2 - 15, inset - 9, 30, 18)
            pen.context.addEllipse(in: cover)
            pen.context.setFillColor(rgb(0x1A1A1C).cgColor)
            pen.context.fillPath()
            pen.context.addEllipse(in: cover.insetBy(dx: 2.2 * pen.unit, dy: 2.2 * pen.unit))
            pen.context.setStrokeColor(NSColor(white: 1, alpha: 0.12).cgColor)
            pen.context.setLineWidth(0.5 * pen.unit)
            pen.context.strokePath()
        }

        // The overload lamp: a jewel in the corner, dark until the pressure is too high.
        let jewel = pen.box(c.width - inset - 10.5, 48 - inset - 10.5, 5.2, 5.2)
        let lit: NSColor? = c.level == .critical ? rgb(0xE8392C) : c.level == .warning ? rgb(0xF2A200) : nil
        pen.context.addEllipse(in: jewel.insetBy(dx: -0.8 * pen.unit, dy: -0.8 * pen.unit))
        pen.context.setFillColor(rgb(0x2B2924).cgColor)
        pen.context.fillPath()
        pen.context.addEllipse(in: jewel)
        pen.context.setFillColor((lit ?? rgb(0x5A1E18)).cgColor)
        pen.context.fillPath()
        pen.context.addEllipse(in: CGRect(x: jewel.minX + jewel.width * 0.2, y: jewel.midY, width: jewel.width * 0.34, height: jewel.height * 0.3))
        pen.context.setFillColor(NSColor(white: 1, alpha: lit == nil ? 0.25 : 0.7).cgColor)
        pen.context.fillPath()
        pen.context.restoreGState()

        // The glass over it all, and the shadow of the case on the card.
        pen.recess(window, depth: 2.4, darkness: 0.6)
        pen.glass(window, strength: 0.2)
    }

    // MARK: Liquid crystal (memory)

    /// A bench instrument's display: the pressure in segment figures, a bar that fills
    /// with it, and three words of which one is showing.
    static func memoryDisplay(_ c: MemoryCanvas) {
        let pen = c.pen
        let (ink, ghost) = pen.display()
        let figure = c.reading.value == nil ? "  " : String(repeating: " ", count: max(0, 2 - c.figure.count)) + c.figure
        // Three figures are drawn smaller, to take the room of two.
        let used = pen.figures(figure, x: 11, y: 10.5, height: figure.count > 2 ? 16.7 : 26, on: ink, off: ghost)
        pen.text("%", pen.system(10, .heavy), ink, x: 11 + used + 3, y: 11)

        let left: CGFloat = 11 + used + 17
        let right = c.width - 11
        var x = left
        for (word, level) in zip(c.reading.words, [PressureLevel.normal, .warning, .critical]) {
            x += pen.annunciator(word, isOn: c.reading.value != nil && c.level == level, ink: ink, x: x, y: 30.5) + 5
        }
        pen.text(c.reading.caption.uppercased(), pen.system(5.4, .heavy), ink, x: left, y: 22.6, kern: 0.35)
        // The bar: twenty-four cells, of which as many are dark as the pressure is high.
        let cells = 24
        let gap: CGFloat = 0.9
        let each = (right - left - gap * CGFloat(cells - 1)) / CGFloat(cells)
        let lit = Int((c.pressure * Double(cells)).rounded())
        for cell in 0..<cells {
            pen.fill(pen.box(left + CGFloat(cell) * (each + gap), 10.5, each, 7), cell < lit ? ink : ink.withAlphaComponent(0.09))
        }
    }

    // MARK: Liquid crystal (checks)

    /// A stopwatch's display: the time the checks have taken in segment figures, a cell
    /// for every check, and three words of which one is showing.
    static func checksDisplay(_ c: ChecksCanvas) {
        let (ink, ghost) = c.display()
        let figure = c.content.figure
        let isSpellable = c.hasChecks && figure.allSatisfy { $0.isNumber || $0 == ":" }
        var x: CGFloat = 11
        if isSpellable {
            x += c.figures(figure, x: x, y: 10.5, height: 26, on: ink, off: ghost)
        } else if c.hasChecks {
            // Past the hour the time has letters in it, which segments cannot spell.
            x += c.text(figure, c.mono(18, .bold), ink, x: x, y: 14)
        } else {
            // Nothing to time: the display says why in plain letters, across its width.
            let font = c.mono(9.5, .bold)
            c.text(c.fitted(c.content.note, font, room: c.width - 22), font, ink, x: 11, y: 20)
            var word: CGFloat = 11
            for name in ["RUN", "PASS", "FAIL"] { word += c.annunciator(name, isOn: false, ink: ink, x: word, y: 32) + 5 }
            for cell in 0..<24 { c.fill(c.box(11 + CGFloat(cell) * (c.width - 22) / 24, 10.5, (c.width - 22) / 24 - 0.9, 4), ink.withAlphaComponent(0.09)) }
            return
        }
        let left = x + 9
        let right = c.width - 11
        var word = left
        for (name, state) in [("RUN", PullRequest.State.running), ("PASS", .passed), ("FAIL", .failed)] {
            word += c.annunciator(name, isOn: c.hasChecks && c.content.state == state, ink: ink, x: word, y: 30.5) + 5
        }
        let font = c.system(5.4, .heavy)
        let line = c.hasChecks ? c.caption(font, fitting: right - left, uppercase: true, kern: 0.35) : c.fitted(c.content.note.uppercased(), font, room: right - left, kern: 0.35)
        c.text(line, font, ink, x: left, y: 22.6, kern: 0.35)
        // A cell for every check, dark once it is done; a failed one is left with a gap.
        let states = c.content.segments
        let cells = max(states.count, 1)
        let gap: CGFloat = cells > 30 ? 0 : 0.9
        let each = (right - left - gap * CGFloat(cells - 1)) / CGFloat(cells)
        for cell in 0..<cells {
            let box = c.box(left + CGFloat(cell) * (each + gap), 10.5, each, 7)
            guard cell < states.count else { c.fill(box, ink.withAlphaComponent(0.09)); continue }
            switch states[cell] {
            case .passed: c.fill(box, ink)
            case .failed:
                c.fill(box, ink)
                c.fill(box.insetBy(dx: 0, dy: 2.2 * c.unit), rgb(0xB2BDA3))
            case .running: c.fill(box, ink.withAlphaComponent(c.content.isLit ? 0.6 : 0.2))
            default: c.fill(box, ink.withAlphaComponent(0.09))
            }
        }
    }

    // MARK: Lamp panel (checks)

    /// A plate of anodised aluminium off a rack of test gear: a jewel lamp for every
    /// check, each in its chromed bezel, and the time on a red timer behind dark glass.
    static func lampPanel(_ c: ChecksCanvas) {
        // The plate, brushed along its length, with the bevel its edge catches light on.
        c.ground(rgb(0x45464A), rgb(0x2A2B2E))
        c.brush(c.full, strength: 0.07)
        c.context.saveGState()
        c.context.addPath(c.shape)
        c.context.setLineWidth(1.6 * c.unit)
        c.context.replacePathWithStrokedPath()
        c.context.clip()
        c.gradient([NSColor(white: 1, alpha: 0.4), NSColor(white: 1, alpha: 0.03), NSColor(white: 0, alpha: 0.45)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))
        c.context.restoreGState()

        // The timer: a window of dark glass let into the plate.
        let timerWidth: CGFloat = 58
        let window = c.rounded(c.box(c.width - 9 - timerWidth, 9, timerWidth, 30), 3.2)
        c.context.addPath(window)
        c.context.setFillColor(rgb(0x120606).cgColor)
        c.context.fillPath()
        let red = rgb(0xFF3A2A)
        let figure = c.content.figure
        let shown = c.hasChecks && figure.allSatisfy({ $0.isNumber || $0 == ":" }) ? figure : " :  "
        // Right-hand end fixed, as a timer's figures are.
        let glyphs = shown.reduce(CGFloat(0)) { $0 + ($1 == ":" ? 17 * 0.26 : 17 * 0.66) } - 17 * 0.14
        if c.hasChecks, shown != figure {
            c.text(figure, c.mono(11, .bold), red, x: c.width - 9 - 5, y: 19.5, align: .right)
        } else {
            c.figures(shown, x: c.width - 9 - 5.5 - glyphs, y: 15.5, height: 17, on: c.hasChecks ? red : red.withAlphaComponent(0.1), off: red.withAlphaComponent(0.1))
        }
        c.recess(window, depth: 1.8, darkness: 0.9)
        c.glass(window, strength: 0.13)
        // The lip round the window, cut into the plate.
        c.context.saveGState()
        c.context.addPath(window.copy(strokingWithWidth: 0.9 * c.unit, lineCap: .butt, lineJoin: .round, miterLimit: 2))
        c.context.clip()
        c.gradient([NSColor(white: 0, alpha: 0.6), NSColor(white: 1, alpha: 0.35)], from: CGPoint(x: 0, y: 39), to: CGPoint(x: 0, y: 9))
        c.context.restoreGState()

        // The legend, engraved: light lettering with the dark of its cut edge above it.
        let room = c.width - 9 - timerWidth - 8 - 11
        let font = c.system(7.6, .semibold)
        let legend = c.hasChecks ? c.caption(font, fitting: room) : "Checks"
        c.text(legend, font, NSColor(white: 0, alpha: 0.55), x: 11, y: 33.6)
        c.text(legend, font, rgb(0xD9DADC), x: 11, y: 33)

        let states = c.content.segments
        guard !states.isEmpty else {
            let small = c.system(7, .regular)
            c.text(c.note(small, room: room), small, rgb(0xD9DADC, 0.6), x: 11, y: 14)
            return
        }
        let pitch = min(11.5, room / CGFloat(states.count))
        let radius = min(4, pitch * 0.36)
        // Too many for lamps to be told apart: a strip of lights in a slot instead.
        guard radius >= 1.7 else {
            let slot = c.rounded(c.box(11, 11.5, room, 6), 3)
            c.context.addPath(slot)
            c.context.setFillColor(rgb(0x101012).cgColor)
            c.context.fillPath()
            c.pills(x: 12, y: 12.5, width: room - 2, height: 4)
            c.recess(slot, depth: 1.2, darkness: 0.8)
            return
        }
        for (index, state) in states.enumerated() {
            let centre = c.point(11 + radius + 0.8 + CGFloat(index) * pitch, 15.5)
            func disc(_ r: CGFloat) -> CGRect { CGRect(x: centre.x - r * c.unit, y: centre.y - r * c.unit, width: 2 * r * c.unit, height: 2 * r * c.unit) }
            // The bezel: a chromed ring, bright where the light falls on it.
            c.context.saveGState()
            c.context.addEllipse(in: disc(radius + 1.15))
            c.context.clip()
            c.gradient([rgb(0xF2F3F5), rgb(0x8C8F94), rgb(0x3D3F43)], from: CGPoint(x: 0, y: 15.5 + radius + 1.2), to: CGPoint(x: 0, y: 15.5 - radius - 1.2))
            c.context.restoreGState()
            c.context.addEllipse(in: disc(radius + 0.25))
            c.context.setFillColor(rgb(0x0C0C0D).cgColor)
            c.context.fillPath()
            // The jewel: lit from behind when its check has finished or is running.
            let (bright, deep): (UInt32, UInt32) =
                switch state {
                case .passed: (0x7CFFA0, 0x119A3C)
                case .failed: (0xFF9A8C, 0xC21F12)
                case .running: (0xFFE08A, 0xC98A00)
                default: (0x4A4C50, 0x232427)
                }
            let isLit = state == .passed || state == .failed || (state == .running && c.content.isLit)
            c.context.saveGState()
            c.context.addEllipse(in: disc(radius))
            c.context.clip()
            if isLit, let glow = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(bright).cgColor, rgb(deep).cgColor] as CFArray, locations: nil)
            {
                let hot = CGPoint(x: centre.x - radius * 0.2 * c.unit, y: centre.y + radius * 0.15 * c.unit)
                c.context.drawRadialGradient(glow, startCenter: hot, startRadius: 0, endCenter: centre, endRadius: radius * c.unit, options: [.drawsAfterEndLocation])
            } else {
                c.context.setFillColor((state == .running ? rgb(0x5C4306) : rgb(deep)).cgColor)
                c.context.fill(disc(radius))
            }
            c.context.restoreGState()
            // The glint on its dome.
            c.context.addEllipse(in: CGRect(x: centre.x - radius * 0.55 * c.unit, y: centre.y + radius * 0.2 * c.unit, width: radius * 0.6 * c.unit, height: radius * 0.42 * c.unit))
            c.context.setFillColor(NSColor(white: 1, alpha: isLit ? 0.6 : 0.2).cgColor)
            c.context.fillPath()
        }
    }
}
