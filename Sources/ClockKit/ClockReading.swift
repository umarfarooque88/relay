import Foundation

/// What a clock face shows: the wall-clock fields of one moment in one time zone.
public struct ClockReading: Equatable, Sendable {
    /// 0...23
    public var hour: Int
    public var minute: Int
    public var second: Int
    /// 1 is Sunday.
    public var weekday: Int
    public var day: Int

    public init(hour: Int, minute: Int, second: Int, weekday: Int = 1, day: Int = 1) {
        self.hour = hour
        self.minute = minute
        self.second = second
        self.weekday = weekday
        self.day = day
    }

    public init(date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute, .second, .weekday, .day], from: date)
        self.init(
            hour: parts.hour ?? 0, minute: parts.minute ?? 0, second: parts.second ?? 0,
            weekday: parts.weekday ?? 1, day: parts.day ?? 1)
    }

    /// 1...12
    public var hour12: Int {
        let hour = hour % 12
        return hour == 0 ? 12 : hour
    }

    public var isAfternoon: Bool { hour >= 12 }

    // Hand positions, as a fraction of a full turn clockwise from twelve o'clock.

    public var hourTurn: Double {
        (Double(hour % 12) + Double(minute) / 60 + Double(second) / 3600) / 12
    }

    public var minuteTurn: Double {
        (Double(minute) + Double(second) / 60) / 60
    }

    public var secondTurn: Double {
        Double(second) / 60
    }

    /// The hour as a face prints it: "9" or "09" on a 12-hour face, "21" on a 24-hour one.
    public func hourText(uses24Hour: Bool, padded: Bool = false) -> String {
        let value = uses24Hour ? hour : hour12
        return padded || uses24Hour ? Self.twoDigits(value) : String(value)
    }

    public var minuteText: String { Self.twoDigits(minute) }
    public var secondText: String { Self.twoDigits(second) }

    /// "AM" or "PM".
    public var period: String { isAfternoon ? "PM" : "AM" }

    /// "Sun" ... "Sat".
    public var weekdayName: String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return names[(weekday - 1 + 7) % 7]
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : String(value)
    }
}
