import Foundation
import Testing

@testable import ClockKit

private let catalog = PlaceCatalog(locale: Locale(identifier: "en_US"))

/// 2026-01-15 08:58:30 UTC, a Thursday.
private let moment = Date(timeIntervalSince1970: 1_768_467_510)

@Test func readsTheTimeInTheChosenZone() throws {
    let california = ClockReading(date: moment, timeZone: try #require(TimeZone(identifier: "America/Los_Angeles")))
    #expect(california.hour == 0)
    #expect(california.minute == 58)
    #expect(california.second == 30)
    #expect(california.hour12 == 12)
    #expect(california.period == "AM")
    #expect(california.weekdayName == "Thu")

    // India is half an hour off the hour, and already into the afternoon.
    let india = ClockReading(date: moment, timeZone: try #require(TimeZone(identifier: "Asia/Kolkata")))
    #expect(india.hour == 14)
    #expect(india.minute == 28)
    #expect(india.period == "PM")

    // Across the date line it is still the same instant, on a different day.
    let samoa = ClockReading(date: moment, timeZone: try #require(TimeZone(identifier: "Pacific/Pago_Pago")))
    #expect(samoa.weekdayName == "Wed")
    #expect(samoa.day == 14)
}

@Test func printsHoursForBothKindsOfClock() {
    let morning = ClockReading(hour: 9, minute: 5, second: 0)
    #expect(morning.hourText(uses24Hour: false) == "9")
    #expect(morning.hourText(uses24Hour: false, padded: true) == "09")
    #expect(morning.hourText(uses24Hour: true) == "09")
    #expect(morning.minuteText == "05")

    let evening = ClockReading(hour: 21, minute: 30, second: 0)
    #expect(evening.hourText(uses24Hour: false) == "9")
    #expect(evening.hourText(uses24Hour: true) == "21")

    #expect(ClockReading(hour: 0, minute: 0, second: 0).hourText(uses24Hour: false) == "12")
    #expect(ClockReading(hour: 0, minute: 0, second: 0).hourText(uses24Hour: true) == "00")
}

@Test func handsPointWhereAWatchWouldPutThem() {
    let three = ClockReading(hour: 15, minute: 0, second: 0)
    #expect(three.hourTurn == 0.25)
    #expect(three.minuteTurn == 0)

    // The hour hand creeps on between hours; the minute hand between minutes.
    let halfPast = ClockReading(hour: 6, minute: 30, second: 30)
    #expect(abs(halfPast.hourTurn - 6.508_333 / 12) < 0.000_01)
    #expect(abs(halfPast.minuteTurn - 30.5 / 60) < 0.000_01)
    #expect(halfPast.secondTurn == 0.5)
}

@Test func findsCitiesThatHaveNoZoneOfTheirOwn() {
    #expect(catalog.search("mumbai").first?.timeZoneID == "Asia/Kolkata")
    #expect(catalog.search("pune").first?.timeZoneID == "Asia/Kolkata")
    #expect(catalog.search("San Fran").first?.name == "San Francisco")
    #expect(catalog.search("beijing").first?.timeZoneID == "Asia/Shanghai")
    #expect(catalog.search("abu dhabi").first?.timeZoneID == "Asia/Dubai")
}

@Test func zonesGoByTheirCurrentNamesAndAnswerToTheirOldOnes() {
    // The system still lists India's zone as "Asia/Calcutta", and reports it as "Asia/Kolkata".
    for identifier in ["Asia/Calcutta", "Asia/Kolkata"] {
        let place = catalog.place(forTimeZoneID: identifier)
        #expect(place.name == "Kolkata")
        #expect(place.region == "India")
        #expect(place.timeZoneID == "Asia/Kolkata")
    }
    #expect(catalog.search("kolkata").first?.name == "Kolkata")
    #expect(catalog.search("calcutta").first?.name == "Kolkata")
    #expect(catalog.search("ist").first?.name == "Kolkata")
    // One entry each, not one per spelling.
    #expect(catalog.places.filter { $0.name == "Kolkata" }.count == 1)
    #expect(catalog.search("kathmandu").filter { $0.region == "Nepal" }.count == 1)
    #expect(catalog.search("kiev").first?.timeZoneID == "Europe/Kyiv")
    // Zones the country table has dropped still say where they are.
    #expect(catalog.place(forTimeZoneID: "America/Montreal").region == "Canada")
    #expect(catalog.places.filter { $0.name == "Montreal" }.count == 1)
}

@Test func findsEveryZoneTheSystemKnows() {
    for identifier in TimeZone.knownTimeZoneIdentifiers where identifier.contains("/") {
        // The same zone, though perhaps under the name it goes by now.
        let offset = TimeZone(identifier: identifier)?.secondsFromGMT(for: moment)
        let place = catalog.place(forTimeZoneID: identifier)
        #expect(place.timeZone.secondsFromGMT(for: moment) == offset, "\(identifier)")
        #expect(!place.region.isEmpty, "\(identifier)")
        #expect(catalog.search(identifier).contains(place), "\(identifier)")
    }
    // Every place in the catalog names a zone that really exists.
    for place in catalog.places {
        #expect(TimeZone(identifier: place.timeZoneID) != nil, "\(place.name)")
    }
    #expect(catalog.places.count > 500)
}

@Test func searchIgnoresCaseAndAccents() {
    #expect(catalog.search("sao paulo").first?.name == "São Paulo")
    #expect(catalog.search("ZÜRICH").first?.timeZoneID == "Europe/Zurich")
    #expect(catalog.search("  tokyo ").first?.timeZoneID == "Asia/Tokyo")
}

@Test func searchUnderstandsCountriesAbbreviationsAndOffsets() throws {
    #expect(catalog.search("japan").contains { $0.timeZoneID == "Asia/Tokyo" })
    #expect(catalog.search("new york").first?.region == "United States")
    #expect(catalog.search("pst").first?.timeZoneID == "America/Los_Angeles")
    #expect(catalog.search("utc").first == PlaceCatalog.utc)

    let india = try #require(catalog.search("UTC+5:30").first)
    #expect(india.name == "GMT+5:30")
    #expect(india.timeZone.secondsFromGMT() == 19_800)
    #expect(try #require(catalog.search("gmt-8").first).timeZone.secondsFromGMT() == -28_800)
    #expect(try #require(catalog.search("+0900").first).timeZone.secondsFromGMT() == 32_400)
    #expect(PlaceCatalog.fixedOffset("+25") == nil)
    #expect(PlaceCatalog.fixedOffset("pune") == nil)

    #expect(catalog.search("zzzzqq").isEmpty)
}

@Test func offersHereAndUTCBeforeAnythingIsTyped() throws {
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let suggestions = catalog.suggestions(local: tokyo)
    #expect(suggestions.first?.name == "Tokyo")
    #expect(suggestions.contains(PlaceCatalog.utc))
    // Here is not offered a second time further down.
    #expect(suggestions.filter { $0.name == "Tokyo" }.count == 1)
    #expect(suggestions.count >= 8)
}

@Test func describesOffsetsTheWayPeopleWriteThem() throws {
    let winter = moment
    #expect(Place(name: "", region: "", timeZoneID: "America/Los_Angeles").offsetText(at: winter) == "GMT-8")
    #expect(Place(name: "", region: "", timeZoneID: "Asia/Kolkata").offsetText(at: winter) == "GMT+5:30")
    #expect(Place(name: "", region: "", timeZoneID: "Asia/Kathmandu").offsetText(at: winter) == "GMT+5:45")
    #expect(PlaceCatalog.utc.offsetText(at: winter) == "GMT")
    // Daylight saving moves it.
    let summer = Date(timeIntervalSince1970: 1_783_000_000)
    #expect(Place(name: "", region: "", timeZoneID: "America/Los_Angeles").offsetText(at: summer) == "GMT-7")
}

@Test func settingsSurviveBeingSaved() throws {
    let place = try #require(catalog.search("cupertino").first)
    var settings = ClockSettings(faceID: "bahnhof", place: place, uses24Hour: false)
    #expect(settings.label == "Cupertino")
    settings.customLabel = "  us-ca "
    #expect(settings.label == "us-ca")

    let saved = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(ClockSettings.self, from: saved) == settings)

    #expect(ClockSettings.localeUses24Hour(Locale(identifier: "en_US")) == false)
    #expect(ClockSettings.localeUses24Hour(Locale(identifier: "de_DE")) == true)
}
