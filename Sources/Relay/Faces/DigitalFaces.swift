import AppKit
import ClockKit

/// Every face, in the order the gallery shows them.
enum WatchFaces {
    static let all: [WatchFace] = [
        WatchFace(id: "relay", name: "Relay", style: "Liquid Glass", showsSeconds: false, draw: relay),
        WatchFace(id: "bahnhof", name: "Bahnhof", style: "Swiss railway", showsSeconds: true, draw: bahnhof),
        WatchFace(id: "ulm", name: "Ulm", style: "Braun functionalism", showsSeconds: true, draw: ulm),
        WatchFace(id: "bauhaus", name: "Dessau", style: "Bauhaus", showsSeconds: true, draw: bauhaus),
        WatchFace(id: "deco", name: "Deco", style: "Art Deco", showsSeconds: false, draw: deco),
        WatchFace(id: "diver", name: "Diver", style: "Tool watch", showsSeconds: true, draw: diver),
        WatchFace(id: "material", name: "Material", style: "Material You", showsSeconds: true, draw: material),
        WatchFace(id: "memphis", name: "Memphis", style: "Milan, 1981", showsSeconds: true, draw: memphis),
        WatchFace(id: "orbit", name: "Orbit", style: "Activity rings", showsSeconds: false, draw: orbit),
        WatchFace(id: "flap", name: "Split-Flap", style: "Departure board", showsSeconds: false, draw: flap),
        WatchFace(id: "nixie", name: "Nixie", style: "Cold-cathode tubes", showsSeconds: false, draw: nixie),
        WatchFace(id: "quartz", name: "Quartz", style: "1980s LCD", showsSeconds: true, draw: quartz),
        WatchFace(id: "grotesk", name: "Grotesk", style: "Swiss typography", showsSeconds: false, draw: grotesk),
        WatchFace(id: "editorial", name: "Editorial", style: "Fashion masthead", showsSeconds: false, draw: editorial),
        WatchFace(id: "terminal", name: "Terminal", style: "Green phosphor", showsSeconds: true, draw: terminal),
        WatchFace(id: "synth", name: "Outrun", style: "Synthwave", showsSeconds: false, draw: synth),
    ]

    static var fallback: WatchFace { all[0] }

    static func face(id: String) -> WatchFace {
        all.first { $0.id == id } ?? fallback
    }

    // MARK: Relay

    /// The companion to the memory bar: no ground of its own, just type on the Dock's glass.
    static func relay(_ c: FaceCanvas) {
        c.clipToShape()
        let dark = c.input.isDark
        if !c.input.isOnGlass {
            // Away from the Dock there is no glass behind it, so it brings a little of its own.
            c.fill(dark ? Ink.white(0.1) : Ink.white(0.55))
        }
        c.gradient(
            [Ink.white(0.09), Ink.white(0.02)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))
        c.rim(0.5, 0.08, 0.2)

        let primary = dark ? Ink.white(0.92) : Ink.black(0.85)
        let secondary = dark ? Ink.white(0.58) : Ink.black(0.52)
        let left: CGFloat = 6
        let available: CGFloat = 48 - 2 * left

        let caption = c.fit(c.input.label, .system(.medium), size: 7.4, minimum: 5.8, width: available)
        c.text(caption.text, caption.font, secondary, x: left, y: 35, align: .left)

        // The figures are never shortened, only made smaller.
        let time = "\(c.reading.hourText(uses24Hour: c.input.uses24Hour)):\(c.reading.minuteText)"
        let figure = c.fit(time, .rounded(.semibold), size: 13.6, minimum: 4, width: available, kern: -0.3)
        c.text(time, figure.font, primary, x: left, y: 19.4, align: .left, kern: -0.3)

        let small = c.font(.rounded(.semibold), 6.4)
        c.text(c.reading.weekdayName, small, secondary, x: left, y: 8.4, align: .left)
        // Opposite the weekday: the half of the day, or on a 24-hour clock the date.
        let corner = c.input.uses24Hour ? "\(c.reading.day)" : c.reading.period
        c.text(corner, small, secondary, x: 48 - left, y: 8.4, align: .right)
    }

    // MARK: Split-Flap

    /// The Solari departure board and the flip clocks it led to: two hinged cards, split
    /// across the middle, on a black frame.
    static func flap(_ c: FaceCanvas) {
        c.clipToShape()
        c.gradient([Ink.hex(0x2A2A2D), Ink.hex(0x101011)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))

        let digits = c.font(.named("DINCondensed-Bold"), 19.6)
        let ivory = Ink.hex(0xF3F0E8)
        let cardWidth: CGFloat = 19.3
        let cardHeight: CGFloat = 22.6
        let bottom: CGFloat = 15.6
        let middle = bottom + cardHeight / 2

        func card(_ text: String, x: CGFloat) {
            let frame = c.box(x, bottom, cardWidth, cardHeight)
            let shape = CGPath(roundedRect: frame, cornerWidth: 2.4 * c.unit, cornerHeight: 2.4 * c.unit, transform: nil)
            c.shadowed(Ink.black(0.7), blur: 1.6, dy: -0.9) {
                c.context.addPath(shape)
                c.context.setFillColor(Ink.hex(0x1B1B1D))
                c.context.fillPath()
            }
            c.context.saveGState()
            c.context.addPath(shape)
            c.context.clip()
            // The upper leaf catches the light; the lower one hangs in its shadow.
            c.context.clip(to: c.box(x, middle, cardWidth, cardHeight / 2))
            c.gradient(
                [Ink.hex(0x3D3D41), Ink.hex(0x2C2C2F)], from: CGPoint(x: 0, y: bottom + cardHeight),
                to: CGPoint(x: 0, y: middle))
            c.context.restoreGState()

            c.context.saveGState()
            c.context.addPath(shape)
            c.context.clip()
            c.context.clip(to: c.box(x, bottom, cardWidth, cardHeight / 2))
            c.gradient(
                [Ink.hex(0x1F1F22), Ink.hex(0x2B2B2E)], from: CGPoint(x: 0, y: middle), to: CGPoint(x: 0, y: bottom))
            c.context.restoreGState()

            c.context.saveGState()
            c.context.addPath(shape)
            c.context.clip()
            c.text(text, digits, ivory, x: x + cardWidth / 2, y: c.baseline(centering: digits, on: middle), kern: 0.2)
            // The split between the leaves, and the light on the lower leaf's top edge.
            c.context.setFillColor(Ink.black(0.85))
            c.context.fill(c.box(x, middle - 0.3, cardWidth, 0.6))
            c.context.setFillColor(Ink.white(0.1))
            c.context.fill(c.box(x, middle - 0.55, cardWidth, 0.25))
            c.context.restoreGState()

            // The hinge pins at either side.
            for pin in [x - 0.5, x + cardWidth - 0.7] {
                c.context.setFillColor(Ink.hex(0x0A0A0B))
                c.context.fill(c.box(pin, middle - 1.5, 1.2, 3))
            }
        }

        let gap: CGFloat = 2.2
        let left = (48 - 2 * cardWidth - gap) / 2
        card(c.reading.hourText(uses24Hour: c.input.uses24Hour), x: left)
        card(c.reading.minuteText, x: left + cardWidth + gap)

        let caption = c.fit(
            c.input.label.uppercased(), .named("DINCondensed-Bold"), size: 6.6, minimum: 5.2, width: 30, kern: 0.7)
        let captionWidth = c.width(caption.text, caption.font, kern: 0.7)
        let period = c.input.uses24Hour ? "" : c.reading.period
        let periodFont = c.font(.named("DINCondensed-Bold"), 6.6)
        let periodWidth = period.isEmpty ? 0 : c.width(period, periodFont, kern: 0.7) + 2.6
        // Caption and AM/PM are set as one centred line, the caption in grey and the period in amber.
        var x = 24 - (captionWidth + periodWidth) / 2
        c.text(caption.text, caption.font, Ink.hex(0x9C9C9F), x: x, y: 5.9, align: .left, kern: 0.7)
        x += captionWidth + 2.6
        if !period.isEmpty {
            c.text(period, periodFont, Ink.hex(0xF2A33A), x: x, y: 5.9, align: .left, kern: 0.7)
        }
        c.rim(0.3, 0.05, 0.1)
    }

    // MARK: Nixie

    /// Cold-cathode tubes, as in 1960s laboratory counters: figures of glowing wire behind glass.
    static func nixie(_ c: FaceCanvas) {
        c.clipToShape()
        c.fill(Ink.hex(0x0C0706))
        c.radialGradient(
            [Ink.hex(0x5A220A, 0.85), Ink.hex(0x2A1006, 0.5), Ink.hex(0x0C0706, 0)], [0, 0.55, 1],
            center: CGPoint(x: 24, y: 27), radius: 27)

        let tubeWidth: CGFloat = 8.7
        let tubeHeight: CGFloat = 22.5
        let bottom: CGFloat = 15
        let inner: CGFloat = 0.7
        let colon: CGFloat = 3.6
        let total = 4 * tubeWidth + 2 * inner + colon
        let left = (48 - total) / 2
        let positions = [
            left, left + tubeWidth + inner, left + 2 * tubeWidth + inner + colon,
            left + 3 * tubeWidth + 2 * inner + colon,
        ]

        let hour = c.reading.hourText(uses24Hour: c.input.uses24Hour, padded: true)
        let figures = Array(hour + c.reading.minuteText)
        let wire = c.font(.named("HelveticaNeue-Light"), 14.6)
        let core = Ink.hex(0xFFE7BE)
        let centre = bottom + tubeHeight / 2 + 0.8

        for (index, x) in positions.enumerated() {
            let frame = c.box(x, bottom, tubeWidth, tubeHeight)
            let radius = tubeWidth / 2 * c.unit
            let glass = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
            // The envelope: barely there, a little lighter where the room reflects in it.
            c.context.saveGState()
            c.context.addPath(glass)
            c.context.clip()
            c.gradient(
                [Ink.white(0.1), Ink.white(0.02), Ink.white(0.05)], [0, 0.45, 1],
                from: CGPoint(x: x, y: 0), to: CGPoint(x: x + tubeWidth, y: 0))
            if c.isLarge {
                // The anode mesh in front of the figures.
                c.context.setStrokeColor(Ink.hex(0xFFB060, 0.07))
                c.context.setLineWidth(0.12 * c.unit)
                var line = x - tubeHeight
                while line < x + tubeWidth {
                    c.context.move(to: c.point(line, bottom))
                    c.context.addLine(to: c.point(line + tubeHeight, bottom + tubeHeight))
                    c.context.move(to: c.point(line + tubeHeight, bottom))
                    c.context.addLine(to: c.point(line, bottom + tubeHeight))
                    line += 1.1
                }
                c.context.strokePath()
            }
            c.context.restoreGState()
            c.context.addPath(glass)
            c.context.setStrokeColor(Ink.white(0.16))
            c.context.setLineWidth(0.3 * c.unit)
            c.context.strokePath()

            // A leading zero on a 12-hour clock stays dark, as an unlit cathode would.
            let isBlank = index == 0 && !c.input.uses24Hour && figures[0] == "0"
            guard !isBlank else { continue }
            let figure = String(figures[index])
            let y = c.baseline(centering: wire, on: centre)
            let middle = x + tubeWidth / 2
            // Three passes: a wide orange haze, a tight hot glow, then the wire itself.
            c.shadowed(Ink.hex(0xFF5A00, 0.95), blur: 4.2) { c.text(figure, wire, Ink.hex(0xFF7A1A), x: middle, y: y) }
            c.shadowed(Ink.hex(0xFF8A2A), blur: 1.4) { c.text(figure, wire, Ink.hex(0xFFA550), x: middle, y: y) }
            c.text(figure, wire, core, x: middle, y: y)
        }

        // The colon: two neon bulbs.
        let colonX = left + 2 * tubeWidth + inner + colon / 2
        for y in [centre - 3.2, centre + 3.2] {
            c.shadowed(Ink.hex(0xFF5A00), blur: 2.2) { c.disc(CGPoint(x: colonX, y: y), 0.75, Ink.hex(0xFFA550)) }
            c.disc(CGPoint(x: colonX, y: y), 0.45, core)
        }

        // The base the tubes stand in, and an engraved brass plate.
        c.context.setFillColor(Ink.hex(0x1A100B))
        c.context.fill(c.box(0, 0, 48, 12.6))
        c.context.setFillColor(Ink.hex(0x4A3320, 0.9))
        c.context.fill(c.box(0, 12.4, 48, 0.35))
        let plate = c.fit(
            c.input.label.uppercased(), .named("Futura-Medium"), size: 4.8, minimum: 3.6, width: 37, kern: 0.8)
        c.text(plate.text, plate.font, Ink.hex(0xC08A4A), x: 24, y: 4.9, kern: 0.8)
        if !c.input.uses24Hour {
            // A small lamp above the tubes for the half of the day.
            let lamp = c.font(.named("Futura-Medium"), 3.7)
            c.shadowed(Ink.hex(0xFF5A00), blur: 1.8) {
                c.text(c.reading.period, lamp, Ink.hex(0xFFB060), x: 24, y: 40.4, kern: 0.7)
            }
        }
        c.rim(0.26, 0.04, 0.1)
    }

    // MARK: Quartz

    /// The digital watch of the 1980s: black segments on grey-green liquid crystal, with
    /// the ghost of every unlit segment showing through.
    static func quartz(_ c: FaceCanvas) {
        c.clipToShape()
        c.gradient([Ink.hex(0xC9D2B8), Ink.hex(0xA9B499)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))
        let ink = Ink.hex(0x1B211D)
        let ghost = Ink.hex(0x1B211D, 0.075)

        // The printed frame around the display.
        let frame = CGPath(
            roundedRect: c.box(2.6, 2.6, 42.8, 42.8), cornerWidth: 8.6 * c.unit, cornerHeight: 8.6 * c.unit,
            transform: nil)
        c.context.addPath(frame)
        c.context.setStrokeColor(Ink.hex(0x1B211D, 0.5))
        c.context.setLineWidth(0.45 * c.unit)
        c.context.strokePath()

        let small: FaceCanvas.Typeface = .named("Menlo-Bold")
        let mode = c.input.uses24Hour ? "24H" : c.reading.period
        let modeWidth = c.text(mode, c.font(small, 4.6), ink, x: 41.4, y: 35.8, align: .right, kern: 0.15)
        let caption = c.fit(
            c.input.label.uppercased(), small, size: 4.6, minimum: 3.5, width: 34.8 - modeWidth - 2, kern: 0.1)
        c.text(caption.text, caption.font, ink, x: 6.6, y: 35.8, align: .left, kern: 0.1)

        // Hours and minutes, leaning as they do on a watch.
        let width: CGFloat = 7.5
        let height: CGFloat = 15.4
        let bottom: CGFloat = 16
        let pair: CGFloat = 1.5
        let colon: CGFloat = 3.6
        let left = (48 - 4 * width - 2 * pair - colon) / 2
        let hour = c.input.uses24Hour ? c.reading.hour : c.reading.hour12
        let figures: [Int?] = [
            hour >= 10 || c.input.uses24Hour ? hour / 10 : nil, hour % 10, c.reading.minute / 10,
            c.reading.minute % 10,
        ]
        let positions = [left, left + width + pair, left + 2 * width + pair + colon, left + 3 * width + 2 * pair + colon]

        c.context.saveGState()
        let lean: CGFloat = 0.07
        let pivot = c.point(0, bottom)
        c.context.concatenate(CGAffineTransform(a: 1, b: 0, c: lean, d: 1, tx: -lean * pivot.y, ty: 0))
        for (index, x) in positions.enumerated() {
            c.segments(
                figures[index], x: x, y: bottom, width: width, height: height, thickness: 1.75, on: ink, off: ghost)
        }
        // The colon blinks with the seconds.
        let colonX = left + 2 * width + pair + colon / 2
        for y in [bottom + height * 0.3, bottom + height * 0.7] {
            c.context.setFillColor(c.reading.second % 2 == 0 ? ink : ghost)
            c.context.fill(c.box(colonX - 0.8, y - 0.8, 1.6, 1.6))
        }
        c.context.restoreGState()

        // Day and date on the left, seconds in small figures on the right.
        let day = "\(c.reading.weekdayName.prefix(2).uppercased()) \(c.reading.day)"
        c.text(day, c.font(small, 5), ink, x: 6.6, y: 7.2, align: .left, kern: 0.15)
        c.segments(
            c.reading.second / 10, x: 32.2, y: 6.6, width: 3.9, height: 6.6, thickness: 0.95, on: ink, off: ghost)
        c.segments(
            c.reading.second % 10, x: 37.3, y: 6.6, width: 3.9, height: 6.6, thickness: 0.95, on: ink, off: ghost)

        // The glass over it: a soft shadow under the top edge.
        c.gradient(
            [Ink.black(0.16), Ink.black(0)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 42))
        c.rim(0.5, 0.0, 0.0)
        edge(c, Ink.black(0.2))
    }

    // MARK: Grotesk

    /// The Swiss poster: one red field, and figures in condensed grotesque set as large
    /// as the sheet allows.
    static func grotesk(_ c: FaceCanvas) {
        c.clipToShape()
        c.gradient([Ink.hex(0xEE1C0E), Ink.hex(0xD90A00)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))

        let figures = c.font(.named("HelveticaNeue-CondensedBlack"), 24.6)
        let cap = figures.capHeight / c.unit
        let left: CGFloat = 4.4
        let lower: CGFloat = 5.4
        let upper = lower + cap + 2.4
        c.text(
            c.reading.hourText(uses24Hour: c.input.uses24Hour, padded: true), figures, Ink.hex(0xFFFFFF), x: left,
            y: upper, align: .left, kern: -0.5)
        c.text(c.reading.minuteText, figures, Ink.hex(0x0B0B0B), x: left, y: lower, align: .left, kern: -0.5)

        // The caption runs up the right-hand edge, as on a poster's margin.
        let caption = c.fit(
            c.input.label.uppercased(), .named("HelveticaNeue-Bold"), size: 4.4, minimum: 3.3, width: 30, kern: 0.45)
        c.context.saveGState()
        let anchor = c.point(43.2, lower)
        c.context.translateBy(x: anchor.x, y: anchor.y)
        c.context.rotate(by: .pi / 2)
        c.context.translateBy(x: -anchor.x, y: -anchor.y)
        c.text(caption.text, caption.font, Ink.hex(0xFFFFFF), x: 43.2, y: lower, align: .left, kern: 0.45)
        c.context.restoreGState()

        if !c.input.uses24Hour {
            let small = c.font(.named("HelveticaNeue-Bold"), 4.6)
            c.text(c.reading.period, small, Ink.hex(0x0B0B0B), x: 43.4, y: upper + cap - small.capHeight / c.unit, align: .right)
        }
        c.rim(0.4, 0.04, 0.1)
    }

    // MARK: Editorial

    /// The fashion masthead: Didot at full contrast on ivory, hairline rules, one drop of vermilion.
    static func editorial(_ c: FaceCanvas) {
        c.clipToShape()
        c.gradient([Ink.hex(0xF8F3EA), Ink.hex(0xEDE6D8)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))
        let ink = Ink.hex(0x191512)
        let vermilion = Ink.hex(0xC9301C)

        let caption = c.fit(c.input.label, .named("Didot-Italic"), size: 7, minimum: 5, width: 36)
        c.text(caption.text, caption.font, ink, x: 24, y: 36.2)
        for y in [32.6, 11.4] as [CGFloat] {
            c.context.setFillColor(ink)
            c.context.fill(c.box(7, y, 34, 0.28))
        }

        // Hours and minutes either side of a vermilion colon, centred as one line.
        let figures = c.font(.named("Didot-Bold"), 16.4)
        let hour = c.reading.hourText(uses24Hour: c.input.uses24Hour)
        let minute = c.reading.minuteText
        let hourWidth = c.width(hour, figures, kern: -0.2)
        let minuteWidth = c.width(minute, figures, kern: -0.2)
        let colon: CGFloat = 3.6
        let total = hourWidth + colon + minuteWidth
        let scale = min(1, 38 / total)
        let baseline = c.baseline(centering: figures, on: 22)
        c.context.saveGState()
        // Narrowed as a whole when the hour has two figures, so the line keeps its weight.
        let pivot = c.point(24, 0)
        c.context.translateBy(x: pivot.x, y: 0)
        c.context.scaleBy(x: scale, y: 1)
        c.context.translateBy(x: -pivot.x, y: 0)
        let left = 24 - total / 2
        c.text(hour, figures, ink, x: left, y: baseline, align: .left, kern: -0.2)
        c.text(minute, figures, ink, x: left + hourWidth + colon, y: baseline, align: .left, kern: -0.2)
        let cap = figures.capHeight / c.unit
        for y in [baseline + cap * 0.24, baseline + cap * 0.76] {
            c.disc(CGPoint(x: left + hourWidth + colon / 2, y: y), 0.95, vermilion)
        }
        c.context.restoreGState()

        let small = c.font(.named("Didot"), 4.3)
        let footer = c.input.uses24Hour
            ? "\(c.reading.weekdayName.uppercased())  ·  \(c.reading.day)"
            : "\(c.reading.weekdayName.uppercased())  ·  \(c.reading.period)"
        c.text(footer, small, ink, x: 24, y: 5.6, kern: 0.7)
        c.rim(0.9, 0.0, 0.0)
        edge(c, Ink.black(0.14))
    }

    // MARK: Terminal

    /// A green-phosphor terminal: the time as the last line of output, cursor still blinking.
    static func terminal(_ c: FaceCanvas) {
        c.clipToShape()
        c.fill(Ink.hex(0x030805))
        c.radialGradient([Ink.hex(0x0E3A1C, 0.9), Ink.hex(0x030805, 0)], center: CGPoint(x: 24, y: 24), radius: 30)

        let green = Ink.hex(0x4DFF88)
        let dim = Ink.hex(0x4DFF88, 0.62)
        let glow = Ink.hex(0x19E65A, 0.9)
        let left: CGFloat = 5.6

        let prompt = c.fit("~/" + c.input.label.lowercased(), .named("Menlo-Regular"), size: 4.9, minimum: 3.8, width: 37)
        c.shadowed(glow, blur: 1.4) { c.text(prompt.text, prompt.font, dim, x: left, y: 36.4, align: .left) }

        let time = "\(c.reading.hourText(uses24Hour: c.input.uses24Hour, padded: true)):\(c.reading.minuteText)"
        let figures = c.font(.named("Menlo-Bold"), 11.9)
        c.shadowed(glow, blur: 3) { c.text(time, figures, green, x: left - 0.3, y: 20.4, align: .left, kern: -0.25) }
        c.text(time, figures, Ink.hex(0xD9FFE6), x: left - 0.3, y: 20.4, align: .left, kern: -0.25)

        let small = c.font(.named("Menlo-Bold"), 5.6)
        let tail = c.input.uses24Hour ? ":\(c.reading.secondText)" : ":\(c.reading.secondText) \(c.reading.period.lowercased())"
        var end = left
        c.shadowed(glow, blur: 1.6) { end += c.text(tail, small, green, x: left, y: 9.4, align: .left) }
        if c.reading.second % 2 == 0 {
            c.shadowed(glow, blur: 1.6) {
                c.context.setFillColor(green)
                c.context.fill(c.box(end + 1.1, 8.6, 3, 5))
            }
        }

        // Scanlines, and the tube darkening towards its corners.
        c.context.setFillColor(Ink.black(0.22))
        let pitch: CGFloat = c.isLarge ? 0.75 : 1.5
        var y: CGFloat = 0
        while y < 48 {
            c.context.fill(c.box(0, y, 48, pitch / 2))
            y += pitch
        }
        c.radialGradient(
            [Ink.black(0), Ink.black(0), Ink.black(0.5)], [0, 0.62, 1], center: CGPoint(x: 24, y: 24), radius: 34)
        c.rim(0.26, 0.04, 0.1)
    }

    // MARK: Outrun

    /// The 1980s as the 2010s remembered them: a striped sun going down over a neon grid.
    static func synth(_ c: FaceCanvas) {
        c.clipToShape()
        let horizon: CGFloat = 17
        let sky = [Ink.hex(0x0B0524), Ink.hex(0x2A0A52), Ink.hex(0x6A1680)]
        func paintSky() {
            c.gradient(sky, [0, 0.6, 1], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: horizon))
        }
        paintSky()

        // The sun, with the sky showing through wider and wider slits towards the horizon.
        let sun = CGPoint(x: 24, y: 28.5)
        let radius: CGFloat = 12.2
        let disc = c.box(sun.x - radius, sun.y - radius, 2 * radius, 2 * radius)
        c.shadowed(Ink.hex(0xFF2D95, 0.8), blur: 5) {
            c.context.setFillColor(Ink.hex(0xFF5A6E))
            c.context.fillEllipse(in: disc)
        }
        c.context.saveGState()
        c.context.addEllipse(in: disc)
        c.context.clip()
        c.gradient(
            [Ink.hex(0xFFE95C), Ink.hex(0xFF9A3D), Ink.hex(0xFF2D95)], [0, 0.5, 1],
            from: CGPoint(x: 0, y: sun.y + radius), to: CGPoint(x: 0, y: sun.y - radius))
        var slit = sun.y + 0.6
        var thickness: CGFloat = 0.55
        while slit > horizon {
            c.context.saveGState()
            c.context.clip(to: c.box(0, slit - thickness, 48, thickness))
            paintSky()
            c.context.restoreGState()
            slit -= 2.5
            thickness += 0.32
        }
        c.context.restoreGState()

        // The ground and its grid, running to a vanishing point on the horizon.
        c.context.saveGState()
        c.context.clip(to: c.box(0, 0, 48, horizon))
        c.gradient([Ink.hex(0x2B0A4A), Ink.hex(0x07021A)], from: CGPoint(x: 0, y: horizon), to: CGPoint(x: 0, y: 0))
        let grid = Ink.hex(0xFF4FD8, 0.75)
        c.context.setStrokeColor(grid)
        c.context.setLineWidth(0.3 * c.unit)
        for column in -6...6 {
            c.context.move(to: c.point(24 + CGFloat(column) * 1.6, horizon))
            c.context.addLine(to: c.point(24 + CGFloat(column) * 10.5, 0))
        }
        var depth: CGFloat = 1
        while depth < 8 {
            let y = horizon - horizon * (1 - 1 / (1 + depth * depth * 0.11))
            c.context.move(to: c.point(0, y))
            c.context.addLine(to: c.point(48, y))
            depth += 1
        }
        c.context.strokePath()
        c.context.restoreGState()
        c.shadowed(Ink.hex(0xFF4FD8), blur: 2) {
            c.context.setFillColor(Ink.hex(0xFFB8F2))
            c.context.fill(c.box(0, horizon - 0.2, 48, 0.4))
        }

        // The time in chrome-white italics with a cyan glow, standing on the grid.
        let time = "\(c.reading.hourText(uses24Hour: c.input.uses24Hour)):\(c.reading.minuteText)"
        let font = c.font(.named("Futura-Bold"), 10.6)
        let width = c.width(time, font, kern: 0.1)
        let baseline: CGFloat = 4.9
        c.context.saveGState()
        let lean: CGFloat = 0.2
        let pivot = c.point(24, baseline)
        c.context.concatenate(CGAffineTransform(a: 1, b: 0, c: lean, d: 1, tx: -lean * pivot.y, ty: 0))
        // A dark plate behind the figures keeps the grid from running through them.
        c.shadowed(Ink.hex(0x07021A), blur: 2.4) {
            c.context.setFillColor(Ink.hex(0x07021A, 0.82))
            c.context.fill(c.box(24 - width / 2 - 1.4, baseline - 1.2, width + 2.8, 10.4))
        }
        c.text(time, font, Ink.hex(0xFF2D95), x: 24.5, y: baseline - 0.45, kern: 0.1)
        c.shadowed(Ink.hex(0x2DE2E6), blur: 2.6) { c.text(time, font, Ink.hex(0xF4FEFF), x: 24, y: baseline, kern: 0.1) }
        c.text(time, font, Ink.hex(0xFFFFFF), x: 24, y: baseline, kern: 0.1)
        c.context.restoreGState()

        if c.isLarge {
            let caption = c.fit(
                c.input.label.uppercased(), .named("Futura-Medium"), size: 3.2, minimum: 2.6, width: 26, kern: 0.9)
            c.text(caption.text, caption.font, Ink.hex(0x2DE2E6, 0.95), x: 24, y: 42.6, kern: 0.9)
        }
        c.rim(0.34, 0.05, 0.12)
    }
}
