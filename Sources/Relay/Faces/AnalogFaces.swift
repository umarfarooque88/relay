import AppKit
import ClockKit

/// The faces with hands.
extension WatchFaces {
    private static let center = CGPoint(x: 24, y: 24)

    // MARK: Bahnhof

    /// The Swiss station clock (Hans Hilfiker, 1944): nothing but black bars on white, and
    /// the red second hand shaped like a dispatcher's signal disc.
    static func bahnhof(_ c: FaceCanvas) {
        c.clipToShape()
        c.gradient([Ink.hex(0xFFFFFF), Ink.hex(0xE9E9E6)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))

        let black = Ink.hex(0x121212)
        if c.isLarge {
            for minute in 0..<60 where minute % 5 != 0 {
                c.stroke(turn: Double(minute) / 60, from: 19.3, to: 21, width: 0.55, black)
            }
        }
        for hour in 0..<12 {
            c.stroke(turn: Double(hour) / 12, from: 15.6, to: 21, width: 1.75, black)
        }

        let red = Ink.hex(0xE2001A)
        c.shadowed(Ink.black(0.28), blur: 1.4, dy: -0.7) {
            c.taperedHand(turn: c.reading.hourTurn, tail: 4.6, length: 12.6, base: 3.3, tip: 2.6, black)
            c.taperedHand(turn: c.reading.minuteTurn, tail: 4.6, length: 19.6, base: 2.6, tip: 1.9, black)
        }
        c.shadowed(Ink.black(0.25), blur: 1, dy: -0.5) {
            c.stroke(turn: c.reading.secondTurn, from: -6.2, to: 13.2, width: 0.7, red)
            c.disc(turnPoint(c.reading.secondTurn, 13.6), 2.5, red)
        }
        c.disc(center, 0.9, red)
        c.rim(0.9, 0.0, 0.0)
        edge(c, Ink.black(0.12))
    }

    // MARK: Ulm

    /// The Braun wall clocks of Dieter Rams and Dietrich Lubs: a matt black dial, white
    /// Akzidenz figures, and one touch of colour on the second hand.
    static func ulm(_ c: FaceCanvas) {
        c.clipToShape()
        c.gradient([Ink.hex(0x232323), Ink.hex(0x0D0D0D)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))

        let white = Ink.hex(0xF4F2EC)
        if c.isLarge {
            for minute in 0..<60 where minute % 5 != 0 {
                c.stroke(turn: Double(minute) / 60, from: 19.9, to: 21.2, width: 0.3, Ink.hex(0xF4F2EC, 0.7))
            }
            for hour in 1...12 {
                c.stroke(turn: Double(hour) / 12, from: 18.9, to: 21.2, width: 0.6, white)
                let font = c.font(.named("HelveticaNeue-Medium"), 4.3)
                let at = turnPoint(Double(hour) / 12, 15.4)
                c.text("\(hour)", font, white, x: at.x, y: c.baseline(centering: font, on: at.y))
            }
            let brand = c.fit(
                c.input.label.lowercased(), .named("HelveticaNeue-Bold"), size: 2.7, minimum: 2.2, width: 15, kern: 0.1)
            c.text(brand.text, brand.font, Ink.hex(0xF4F2EC, 0.85), x: 24, y: 30.6, kern: 0.1)
        } else {
            for hour in 0..<12 {
                let isQuarter = hour % 3 == 0
                c.stroke(
                    turn: Double(hour) / 12, from: isQuarter ? 15.8 : 17.6, to: 21, width: isQuarter ? 1.3 : 0.9,
                    white)
            }
        }

        c.shadowed(Ink.black(0.6), blur: 1.2, dy: -0.6) {
            c.stroke(turn: c.reading.hourTurn, from: -2.4, to: 11.4, width: 2.5, white)
            c.stroke(turn: c.reading.minuteTurn, from: -2.4, to: 18.6, width: 1.7, white)
        }
        let yellow = Ink.hex(0xF9C400)
        c.shadowed(Ink.black(0.5), blur: 1, dy: -0.4) {
            c.stroke(turn: c.reading.secondTurn, from: -5.2, to: 19.2, width: 0.65, yellow)
            c.disc(center, 1.9, yellow)
        }
        c.disc(center, 0.45, Ink.hex(0x1A1A1A))
        c.rim(0.3, 0.05, 0.1)
    }

    // MARK: Bauhaus

    /// Dessau, 1923: the circle, the square and the triangle, in red, blue and yellow.
    static func bauhaus(_ c: FaceCanvas) {
        c.clipToShape()
        c.fill(Ink.hex(0xEDE3CC))
        let black = Ink.hex(0x161616)
        let red = Ink.hex(0xD8301F)
        let blue = Ink.hex(0x1B4C9B)
        let yellow = Ink.hex(0xF3B200)

        c.ring(20.4, width: 0.85, black)
        for hour in 0..<12 {
            let turn = Double(hour) / 12
            switch hour {
            case 0:
                c.polygon(turn: turn, [(-2.3, 18.6), (2.3, 18.6), (0, 14.4)], black)
            case 3, 6, 9:
                c.polygon(turn: turn, [(-1.2, 15.2), (1.2, 15.2), (1.2, 17.6), (-1.2, 17.6)], black)
            default:
                c.disc(turnPoint(turn, 16.6), 0.75, black)
            }
        }

        c.stroke(turn: c.reading.minuteTurn, from: -3, to: 17.4, width: 2.4, blue)
        c.stroke(turn: c.reading.hourTurn, from: -3, to: 10.6, width: 4.2, red)
        c.disc(center, 3.5, black)
        c.disc(center, 2.5, yellow)

        // The seconds are a bead running round the ring.
        let bead = turnPoint(c.reading.secondTurn, 20.4)
        c.disc(bead, 2.1, black)
        c.disc(bead, 1.3, yellow)
        c.rim(0.8, 0.0, 0.0)
        edge(c, Ink.black(0.14))
    }

    // MARK: Deco

    /// The jazz age: a sunburst in gold on midnight blue, with faceted dauphine hands.
    static func deco(_ c: FaceCanvas) {
        c.clipToShape()
        c.fill(Ink.hex(0x060A12))
        c.radialGradient([Ink.hex(0x1F3354), Ink.hex(0x0E1828), Ink.hex(0x060A12)], [0, 0.6, 1], center: center, radius: 30)

        let gold = Ink.hex(0xD9B56C)
        let pale = Ink.hex(0xF6E4AE)
        let deep = Ink.hex(0x9A7632)

        // The sunburst: fine rays between the hour marks.
        for ray in 0..<60 where ray % 5 != 0 {
            let long = ray % 5 == 2 || ray % 5 == 3
            c.stroke(
                turn: Double(ray) / 60, from: long ? 9.5 : 12.5, to: 18.6, width: 0.28,
                Ink.hex(0xD9B56C, long ? 0.42 : 0.28))
        }
        c.ring(20.9, width: 0.55, gold)
        c.ring(19.6, width: 0.22, Ink.hex(0xD9B56C, 0.8))

        for hour in 0..<12 {
            let turn = Double(hour) / 12
            let isQuarter = hour % 3 == 0
            let inner: CGFloat = isQuarter ? 12.2 : 15
            let half: CGFloat = isQuarter ? 1.25 : 0.7
            let waist = inner + (18.6 - inner) * 0.62
            // A long diamond, lit on one side.
            c.polygon(turn: turn, [(0, inner), (-half, waist), (0, 18.6)], pale)
            c.polygon(turn: turn, [(0, inner), (half, waist), (0, 18.6)], deep)
        }

        if c.isLarge {
            let signature = c.fit(
                c.input.label.uppercased(), .named("Copperplate"), size: 2.6, minimum: 2.1, width: 20, kern: 0.5)
            c.text(signature.text, signature.font, Ink.hex(0xD9B56C, 0.9), x: 24, y: 14.2, kern: 0.5)
        }

        func dauphine(_ turn: Double, length: CGFloat, half: CGFloat) {
            c.shadowed(Ink.black(0.6), blur: 1.3, dy: -0.6) {
                c.polygon(turn: turn, [(0, -2.6), (-half, 2.2), (0, length), (half, 2.2)], gold)
            }
            c.polygon(turn: turn, [(0, -2.6), (-half, 2.2), (0, length)], pale)
            c.polygon(turn: turn, [(0, -2.6), (half, 2.2), (0, length)], deep)
        }
        dauphine(c.reading.hourTurn, length: 11.8, half: 1.9)
        dauphine(c.reading.minuteTurn, length: 18.2, half: 1.45)
        c.disc(center, 1.5, deep)
        c.disc(center, 1.0, pale)
        c.rim(0.4, 0.05, 0.12)
    }

    // MARK: Diver

    /// The tool watch: a sunburst blue dial, fat luminous plots, a minute bezel, and an
    /// orange minute hand, because under water the minutes are the ones that matter.
    static func diver(_ c: FaceCanvas) {
        c.clipToShape()
        c.fill(Ink.hex(0x050D18))
        let lume = Ink.hex(0xE9F5DF)
        let steel = Ink.hex(0xB9C4CF)
        let orange = Ink.hex(0xFF6A13)

        // The bezel: sixty clicks, a luminous pip at the top.
        c.ring(21.3, width: 4.6, Ink.hex(0x0B1524))
        c.ring(23.6, width: 0.3, Ink.hex(0x8794A3, 0.5))
        for minute in 0..<60 {
            let turn = Double(minute) / 60
            if minute == 0 {
                c.polygon(turn: 0, [(-1.9, 23.1), (1.9, 23.1), (0, 19.8)], lume)
            } else if minute % 5 == 0 {
                c.stroke(turn: turn, from: 19.9, to: 22.9, width: minute % 15 == 0 ? 1.1 : 0.7, steel)
            } else if c.isLarge, minute < 20 {
                c.stroke(turn: turn, from: 20.9, to: 22.3, width: 0.3, Ink.hex(0xB9C4CF, 0.8))
            }
        }

        // The dial, lighter where the light strikes its brushed surface.
        c.context.saveGState()
        c.context.addEllipse(in: c.box(24 - 18.9, 24 - 18.9, 37.8, 37.8))
        c.context.clip()
        c.radialGradient(
            [Ink.hex(0x2F6FB4), Ink.hex(0x154A85), Ink.hex(0x0A2A52)], [0, 0.55, 1],
            center: CGPoint(x: 19, y: 31), radius: 30)
        c.context.restoreGState()
        c.ring(18.9, width: 0.5, Ink.hex(0xD5DEE7, 0.75))

        func plot(_ body: () -> Void) {
            c.shadowed(Ink.black(0.45), blur: 0.8, dy: -0.4, body)
        }
        for hour in 0..<12 {
            let turn = Double(hour) / 12
            switch hour {
            case 0:
                plot { c.polygon(turn: turn, [(-2.3, 16.6), (2.3, 16.6), (0, 12.2)], lume) }
            case 6, 9:
                plot { c.polygon(turn: turn, [(-1.05, 12.2), (1.05, 12.2), (1.05, 16.6), (-1.05, 16.6)], lume) }
            case 3 where c.isLarge:
                // The date, in a window.
                let window = c.box(36.2, 22, 5.2, 4)
                c.context.setFillColor(Ink.hex(0xF4F5F2))
                c.context.fill(window)
                let font = c.font(.named("HelveticaNeue-Bold"), 3)
                c.text("\(c.reading.day)", font, Ink.hex(0x10151B), x: 38.8, y: c.baseline(centering: font, on: 24))
            default:
                plot { c.disc(turnPoint(turn, 14.9), 1.55, lume) }
            }
        }
        if c.isLarge {
            let signature = c.fit(
                c.input.label.uppercased(), .named("HelveticaNeue-Bold"), size: 2.3, minimum: 1.9, width: 18, kern: 0.4)
            c.text(signature.text, signature.font, Ink.hex(0xF4F5F2, 0.92), x: 24, y: 15.6, kern: 0.4)
            c.text("200m", c.font(.named("HelveticaNeue-Medium"), 2), orange, x: 24, y: 12.6, kern: 0.2)
        }

        // Sword hands: steel with a luminous fill.
        func sword(_ turn: Double, length: CGFloat, half: CGFloat, frame: CGColor) {
            c.shadowed(Ink.black(0.5), blur: 1.2, dy: -0.6) {
                c.polygon(
                    turn: turn, [(-half * 0.5, -2.4), (half * 0.5, -2.4), (half, length - 3), (0, length), (-half, length - 3)],
                    frame)
            }
            let inset = half * 0.48
            c.polygon(
                turn: turn, [(-inset * 0.7, 2.6), (inset * 0.7, 2.6), (inset, length - 3.4), (0, length - 1.5), (-inset, length - 3.4)],
                lume)
        }
        sword(c.reading.hourTurn, length: 10.8, half: 1.9, frame: steel)
        sword(c.reading.minuteTurn, length: 17, half: 1.6, frame: orange)
        c.shadowed(Ink.black(0.4), blur: 0.8, dy: -0.4) {
            c.stroke(turn: c.reading.secondTurn, from: -4.4, to: 17.4, width: 0.45, Ink.hex(0xF4F5F2))
            c.disc(turnPoint(c.reading.secondTurn, 13), 1.05, lume)
        }
        c.disc(center, 1.25, steel)
        c.disc(center, 0.5, Ink.hex(0x1B2733))
        c.rim(0.34, 0.05, 0.12)
    }

    // MARK: Memphis

    /// Milan, 1981: Sottsass and friends, who thought good taste was the problem. Flat
    /// colour, hard shadows, and shapes that are there because they are fun.
    static func memphis(_ c: FaceCanvas) {
        c.clipToShape()
        c.fill(Ink.hex(0xFFC9DC))
        let black = Ink.hex(0x151515)
        let yellow = Ink.hex(0xFFD43A)
        let teal = Ink.hex(0x24C3B3)
        let blue = Ink.hex(0x3B7BFF)

        // A triangle, a quarter circle and a squiggle, pinned to the corners.
        c.context.addLines(between: [c.point(0, 48), c.point(17, 48), c.point(0, 31)])
        c.context.setFillColor(yellow)
        c.context.fillPath()
        c.disc(CGPoint(x: 48, y: 0), 15.5, teal)
        c.context.setStrokeColor(blue)
        c.context.setLineWidth(1.5 * c.unit)
        c.context.setLineJoin(.round)
        c.context.setLineCap(.round)
        c.context.addLines(between: [
            c.point(30.5, 42), c.point(33.2, 44.8), c.point(35.9, 42), c.point(38.6, 44.8), c.point(41.3, 42),
            c.point(44, 44.8),
        ])
        c.context.strokePath()
        // Confetti.
        let dashes: [(CGFloat, CGFloat, CGFloat)] = [(5, 13, 0.6), (9.5, 5.2, -0.7), (17.5, 2.8, 0.2), (3.6, 22.5, 1.3), (44, 31, 0.9), (43.5, 21, -0.4)]
        c.context.setStrokeColor(black)
        c.context.setLineWidth(0.8 * c.unit)
        for (x, y, angle) in dashes {
            c.context.move(to: c.point(x - 1.1 * cos(angle), y - 1.1 * sin(angle)))
            c.context.addLine(to: c.point(x + 1.1 * cos(angle), y + 1.1 * sin(angle)))
        }
        c.context.strokePath()

        // The dial stands off the ground on a hard shadow.
        c.disc(CGPoint(x: 25.7, y: 22.3), 15.2, black)
        c.disc(center, 15.2, black)
        c.disc(center, 14, Ink.hex(0xFFFDF7))
        for hour in 0..<12 {
            if hour % 3 == 0 {
                c.stroke(turn: Double(hour) / 12, from: 10.4, to: 12.6, width: 1.2, black)
            } else {
                c.disc(turnPoint(Double(hour) / 12, 11.6), 0.5, black)
            }
        }

        c.stroke(turn: c.reading.minuteTurn, from: 0, to: 11, width: 2.2, blue, cap: .round)
        c.stroke(turn: c.reading.hourTurn, from: 0, to: 7, width: 2.9, black, cap: .round)
        c.disc(center, 2.3, black)
        c.disc(center, 1.45, yellow)
        let bead = turnPoint(c.reading.secondTurn, 11.6)
        c.disc(bead, 1.75, black)
        c.disc(bead, 1.1, Ink.hex(0xFF4D6D))
        c.rim(0.8, 0.0, 0.0)
        edge(c, Ink.black(0.14))
    }

    // MARK: Material

    /// Material You: a scalloped tonal shape, and hands as soft as the rest of the system.
    static func material(_ c: FaceCanvas) {
        c.clipToShape()
        c.fill(Ink.hex(0xF7F2FA))

        let cookie = CGMutablePath()
        let steps = 360
        for step in 0...steps {
            let turn = Double(step) / Double(steps)
            let radius = 20.3 + 1.15 * cos(CGFloat(turn) * 2 * .pi * 12)
            let at = c.dial(turn, radius)
            if step == 0 { cookie.move(to: at) } else { cookie.addLine(to: at) }
        }
        cookie.closeSubpath()
        c.context.addPath(cookie)
        c.context.setFillColor(Ink.hex(0xE4D7FB))
        c.context.fillPath()

        c.stroke(turn: c.reading.minuteTurn, from: 0, to: 14.6, width: 4.3, Ink.hex(0x7359B6), cap: .round)
        c.stroke(turn: c.reading.hourTurn, from: 0, to: 8.8, width: 4.3, Ink.hex(0x24104F), cap: .round)
        c.disc(turnPoint(c.reading.secondTurn, 16.4), 1.55, Ink.hex(0xB5446E))
        c.rim(0.9, 0.0, 0.0)
        edge(c, Ink.hex(0x24104F, 0.1))
    }

    // MARK: Orbit

    /// Activity rings turned into a clock: the outer ring fills with the minutes, the inner
    /// with the hours, and the time is spelled out in the middle.
    static func orbit(_ c: FaceCanvas) {
        c.clipToShape()
        c.gradient([Ink.hex(0x101013), Ink.hex(0x000000)], from: CGPoint(x: 0, y: 48), to: CGPoint(x: 0, y: 0))

        func ringOf(radius: CGFloat, turn: Double, _ color: UInt32, _ bright: UInt32) {
            c.ring(radius, width: 3.7, Ink.hex(color, 0.2))
            // Never quite empty: the rounded start of the ring is always showing.
            c.arc(radius: radius, width: 3.7, from: 0, to: max(turn, 0.001), Ink.hex(color))
            // The leading end is lighter, and casts a little shadow on what it overlaps.
            c.shadowed(Ink.black(0.55), blur: 1.1) {
                c.disc(turnPoint(turn, radius), 1.85, Ink.hex(bright))
            }
        }
        ringOf(radius: 19.8, turn: c.reading.minuteTurn, 0xFA114F, 0xFF4A80)
        ringOf(radius: 15.3, turn: c.reading.hourTurn, 0x9BEA00, 0xC6FF52)

        let font = c.font(.rounded(.bold), 8.4)
        let cap = font.capHeight / c.unit
        let gap: CGFloat = 1.5
        c.text(
            c.reading.hourText(uses24Hour: c.input.uses24Hour, padded: true), font, Ink.white(0.96), x: 24,
            y: 24 + gap / 2, kern: -0.2)
        c.text(c.reading.minuteText, font, Ink.hex(0x00D7F5), x: 24, y: 24 - gap / 2 - cap, kern: -0.2)
        c.rim(0.28, 0.04, 0.1)
    }

    // MARK: Shared

    /// A point on the dial in face units: `turn` clockwise from twelve, `radius` out from the centre.
    private static func turnPoint(_ turn: Double, _ radius: CGFloat) -> CGPoint {
        let angle = CGFloat(turn) * 2 * .pi
        return CGPoint(x: 24 + radius * sin(angle), y: 24 + radius * cos(angle))
    }

    /// Light faces need a hairline to end against a light Dock.
    static func edge(_ c: FaceCanvas, _ color: CGColor) {
        c.context.saveGState()
        c.context.addPath(c.shape)
        c.context.clip()
        c.context.addPath(c.shape)
        c.context.setStrokeColor(color)
        c.context.setLineWidth(2 * max(0.5, c.unit * 0.4))
        c.context.strokePath()
        c.context.restoreGState()
    }
}
