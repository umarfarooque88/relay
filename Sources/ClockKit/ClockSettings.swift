import Foundation

/// A city (or a bare time zone) the clock can be set to.
public struct Place: Hashable, Codable, Sendable, Identifiable {
    /// "Cupertino"
    public var name: String
    /// "United States"
    public var region: String
    /// "America/Los_Angeles"
    public var timeZoneID: String

    public init(name: String, region: String, timeZoneID: String) {
        self.name = name
        self.region = region
        self.timeZoneID = timeZoneID
    }

    public var id: String { "\(name)|\(region)|\(timeZoneID)" }

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .gmt }

    /// "GMT-8", "GMT+5:30" at the given moment (daylight saving included).
    public func offsetText(at date: Date = Date()) -> String {
        Self.offsetText(seconds: timeZone.secondsFromGMT(for: date))
    }

    static func offsetText(seconds: Int) -> String {
        guard seconds != 0 else { return "GMT" }
        let minutes = abs(seconds) / 60
        let sign = seconds < 0 ? "-" : "+"
        let remainder = minutes % 60
        return remainder == 0
            ? "GMT\(sign)\(minutes / 60)"
            : "GMT\(sign)\(minutes / 60):\(remainder < 10 ? "0" : "")\(remainder)"
    }
}

/// Everything the user chooses about the clock.
public struct ClockSettings: Codable, Equatable, Sendable {
    public var faceID: String
    public var place: Place
    /// The user's own caption for the clock; empty shows the place's name.
    public var customLabel: String
    public var uses24Hour: Bool

    public init(faceID: String, place: Place, customLabel: String = "", uses24Hour: Bool) {
        self.faceID = faceID
        self.place = place
        self.customLabel = customLabel
        self.uses24Hour = uses24Hour
    }

    /// The caption a face prints.
    public var label: String {
        let custom = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? place.name : custom
    }

    /// Whether clocks in this locale normally run to 24.
    public static func localeUses24Hour(_ locale: Locale = .current) -> Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? ""
        return !format.contains("a")
    }
}
