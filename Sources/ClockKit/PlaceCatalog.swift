import Foundation

/// The places the clock can be set to without going online: one for every time zone the
/// system knows, plus the large cities that have no zone named after them (Mumbai, San
/// Francisco, Beijing…). Any other city is looked up online by the app.
public struct PlaceCatalog: Sendable {
    public static let shared = PlaceCatalog()

    public let places: [Place]
    private let entries: [Entry]
    /// "pst" → "America/Los_Angeles"
    private let abbreviations: [String: String]

    private struct Entry: Sendable {
        let place: Place
        let name: String
        /// The name's words, and those of any older name the place has gone by.
        let nameWords: [String]
        let region: String
        let words: [String]
        /// The zone's identifier, and any older ones, with spaces for underscores.
        let zone: String
        /// Named after its time zone, so it stands for the zone when one is asked for by name.
        let isZoneCity: Bool
    }

    /// `zoneTable` is the text of the system's zone.tab, which says which country each zone
    /// belongs to. Without it a zone's region is its part of the world ("Asia").
    public init(
        zoneIdentifiers: [String] = TimeZone.knownTimeZoneIdentifiers,
        zoneTable: String? = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8),
        locale: Locale = .current
    ) {
        func country(_ code: String) -> String? { locale.localizedString(forRegionCode: code) }

        var countryOfZone = Self.countriesOfUnlistedZones
        for line in (zoneTable ?? "").split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t")
            if fields.count >= 3 { countryOfZone[String(fields[2])] = String(fields[0]) }
        }

        var entries: [Entry] = []
        var seen = Set<String>()
        func add(_ place: Place, formerIdentifiers: [String] = [], isZoneCity: Bool) {
            let name = Self.fold(place.name)
            guard seen.insert("\(name)|\(place.timeZoneID)").inserted else { return }
            let region = Self.fold(place.region)
            let formerNames = formerIdentifiers.map { Self.fold(Self.cityName(of: $0)) }
            let nameWords = Self.words(name) + formerNames.flatMap(Self.words)
            entries.append(
                Entry(
                    place: place, name: name, nameWords: nameWords, region: region,
                    words: nameWords + Self.words(region),
                    zone: ([place.timeZoneID] + formerIdentifiers)
                        .map { Self.fold($0.replacingOccurrences(of: "_", with: " ")) }.joined(separator: " "),
                    isZoneCity: isZoneCity))
        }

        // The system still lists some zones under names they have since given up (India's
        // as "Asia/Calcutta"). Each zone appears once, under its current name, and answers
        // to the old one as well.
        var former: [String: [String]] = [:]
        var current: [String] = []
        for identifier in zoneIdentifiers {
            let canonical = Self.canonical(identifier)
            if canonical != identifier { former[canonical, default: []].append(identifier) }
            if !current.contains(canonical) { current.append(canonical) }
        }
        for identifier in current {
            let parts = identifier.split(separator: "/")
            guard parts.count >= 2 else { continue }
            let plain = Self.cityName(of: identifier)
            let region = countryOfZone[identifier].flatMap(country) ?? String(parts[0])
            add(
                Place(name: Self.properNames[plain] ?? plain, region: region, timeZoneID: identifier),
                formerIdentifiers: former[identifier] ?? [], isZoneCity: true)
        }
        for (name, code, zone) in Self.cities where TimeZone(identifier: zone) != nil {
            add(Place(name: name, region: country(code) ?? code, timeZoneID: zone), isZoneCity: false)
        }

        self.entries = entries
        places = entries.map(\.place)
        var abbreviations: [String: String] = [:]
        for (abbreviation, zone) in TimeZone.abbreviationDictionary {
            abbreviations[Self.fold(abbreviation)] = Self.canonical(zone)
        }
        self.abbreviations = abbreviations
    }

    public static let utc = Place(name: "UTC", region: "Universal Time", timeZoneID: "GMT")

    /// The place that stands for a time zone: the city the zone is named after.
    public func place(forTimeZoneID identifier: String) -> Place {
        let identifier = Self.canonical(identifier)
        if let entry = entries.first(where: { $0.isZoneCity && $0.place.timeZoneID == identifier }) {
            return entry.place
        }
        if identifier == "GMT" || identifier == "UTC" { return Self.utc }
        return Place(name: Self.cityName(of: identifier), region: "", timeZoneID: identifier)
    }

    /// A zone's identifier as it is spelled today.
    static func canonical(_ identifier: String) -> String {
        guard let renamed = renamedZones[identifier], TimeZone(identifier: renamed) != nil else { return identifier }
        return renamed
    }

    /// "Los Angeles" from "America/Los_Angeles".
    private static func cityName(of identifier: String) -> String {
        (identifier.split(separator: "/").last.map(String.init) ?? identifier)
            .replacingOccurrences(of: "_", with: " ")
    }

    /// What to offer before anything is typed: here, UTC, and a spread of the world.
    public func suggestions(local: TimeZone = .current) -> [Place] {
        var result = [place(forTimeZoneID: local.identifier), Self.utc]
        let spread = [
            "San Francisco", "New York", "London", "Paris", "Dubai", "Mumbai", "Singapore", "Tokyo", "Sydney",
        ]
        for name in spread {
            if let entry = entries.first(where: { $0.place.name == name }), !result.contains(entry.place) {
                result.append(entry.place)
            }
        }
        return result
    }

    /// Places matching what has been typed, best first. Understands city names ("pune"),
    /// countries ("japan"), zone abbreviations ("pst"), zone names ("america/chicago") and
    /// fixed offsets ("utc+5:30").
    public func search(_ query: String, limit: Int = 40) -> [Place] {
        let folded = Self.fold(query).trimmingCharacters(in: .whitespaces)
        guard !folded.isEmpty else { return suggestions() }

        var fixed: [Place] = []
        if ["utc", "gmt", "z", "zulu"].contains(folded) { fixed.append(Self.utc) }
        if let offset = Self.fixedOffset(folded) { fixed.append(offset) }

        let zoneQuery = folded.replacingOccurrences(of: "_", with: " ")
        let tokens = Self.words(folded)
        let abbreviated = abbreviations[folded]
        var scored: [(score: Int, place: Place)] = []
        for entry in entries {
            let score: Int
            if entry.name == folded {
                score = 0
            } else if entry.isZoneCity, entry.place.timeZoneID == abbreviated {
                score = 1
            } else if entry.name.hasPrefix(folded) {
                score = 2
            } else if entry.nameWords.contains(where: { $0.hasPrefix(folded) }) {
                score = 3
            } else if tokens.count > 1,
                tokens.allSatisfy({ token in entry.words.contains { $0.hasPrefix(token) } })
            {
                score = 4
            } else if entry.region.hasPrefix(folded) {
                score = 5
            } else if folded.count >= 3, entry.name.contains(folded) {
                score = 6
            } else if folded.count >= 3, entry.zone.contains(zoneQuery) {
                score = 7
            } else {
                continue
            }
            scored.append((score, entry.place))
        }
        scored.sort { ($0.score, $0.place.name) < ($1.score, $1.place.name) }
        return Array((fixed + scored.map(\.place)).prefix(limit))
    }

    /// "utc+5:30", "gmt-8", "+0530" as a zone that never moves.
    static func fixedOffset(_ text: String) -> Place? {
        var rest = Substring(text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "−", with: "-"))
        for prefix in ["utc", "gmt"] where rest.hasPrefix(prefix) { rest = rest.dropFirst(prefix.count) }
        guard let sign = rest.first, sign == "+" || sign == "-" else { return nil }
        let digits = rest.dropFirst()
        let hours: Int?
        let minutes: Int?
        if let colon = digits.firstIndex(of: ":") {
            hours = Int(digits[..<colon])
            minutes = Int(digits[digits.index(after: colon)...])
        } else if digits.count > 2 {
            hours = Int(digits.dropLast(2))
            minutes = Int(digits.suffix(2))
        } else {
            hours = Int(digits)
            minutes = 0
        }
        guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber || $0 == ":" }),
            let hours, let minutes, hours <= 14, minutes < 60
        else { return nil }
        let seconds = (hours * 3600 + minutes * 60) * (sign == "-" ? -1 : 1)
        guard let zone = TimeZone(secondsFromGMT: seconds) else { return nil }
        return Place(name: Place.offsetText(seconds: seconds), region: "Fixed offset", timeZoneID: zone.identifier)
    }

    /// Lower case, without accents, so "sao paulo" finds "São Paulo".
    public static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    private static func words(_ folded: String) -> [String] {
        folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// Zones the system lists under a name they no longer go by, and the name they go by now.
    private static let renamedZones = [
        "Asia/Calcutta": "Asia/Kolkata", "Asia/Katmandu": "Asia/Kathmandu", "Asia/Rangoon": "Asia/Yangon",
        "Europe/Kiev": "Europe/Kyiv", "America/Godthab": "America/Nuuk", "Pacific/Truk": "Pacific/Chuuk",
        "Pacific/Ponape": "Pacific/Pohnpei", "Pacific/Enderbury": "Pacific/Kanton",
    ]

    /// Zones the system knows that zone.tab has dropped, and the countries they are in.
    private static let countriesOfUnlistedZones = [
        "America/Montreal": "CA", "America/Nipigon": "CA", "America/Pangnirtung": "CA",
        "America/Rainy_River": "CA", "America/Thunder_Bay": "CA", "America/Yellowknife": "CA",
        "America/Santa_Isabel": "MX", "America/Shiprock": "US", "Antarctica/South_Pole": "AQ",
        "Asia/Choibalsan": "MN", "Asia/Chongqing": "CN", "Asia/Harbin": "CN", "Asia/Kashgar": "CN",
        "Australia/Currie": "AU", "Europe/Uzhgorod": "UA", "Europe/Zaporozhye": "UA", "Pacific/Johnston": "UM",
    ]

    /// Zone names are plain ASCII; these are how the cities are actually written.
    private static let properNames = [
        "Sao Paulo": "São Paulo", "Ho Chi Minh": "Ho Chi Minh City", "St Johns": "St. John's",
        "Bogota": "Bogotá", "Reykjavik": "Reykjavík", "Zurich": "Zürich", "Chisinau": "Chișinău",
        "Asuncion": "Asunción", "Belem": "Belém", "Cancun": "Cancún", "Cordoba": "Córdoba",
        "Cuiaba": "Cuiabá", "Maceio": "Maceió", "Mazatlan": "Mazatlán", "Merida": "Mérida",
        "Noumea": "Nouméa", "Tucuman": "Tucumán", "Yaounde": "Yaoundé", "Lome": "Lomé",
        "Sao Tome": "São Tomé", "Curacao": "Curaçao", "DumontDUrville": "Dumont d'Urville",
    ]

    /// Large cities that share another city's time zone: name, country code, zone.
    private static let cities: [(String, String, String)] = [
        // North America
        ("San Francisco", "US", "America/Los_Angeles"), ("San Jose", "US", "America/Los_Angeles"),
        ("San Diego", "US", "America/Los_Angeles"), ("Seattle", "US", "America/Los_Angeles"),
        ("Portland", "US", "America/Los_Angeles"), ("Las Vegas", "US", "America/Los_Angeles"),
        ("Sacramento", "US", "America/Los_Angeles"), ("Cupertino", "US", "America/Los_Angeles"),
        ("Palo Alto", "US", "America/Los_Angeles"), ("Salt Lake City", "US", "America/Denver"),
        ("Dallas", "US", "America/Chicago"), ("Houston", "US", "America/Chicago"),
        ("Austin", "US", "America/Chicago"), ("San Antonio", "US", "America/Chicago"),
        ("Minneapolis", "US", "America/Chicago"), ("St. Louis", "US", "America/Chicago"),
        ("New Orleans", "US", "America/Chicago"), ("Nashville", "US", "America/Chicago"),
        ("Kansas City", "US", "America/Chicago"), ("Washington", "US", "America/New_York"),
        ("Boston", "US", "America/New_York"), ("Miami", "US", "America/New_York"),
        ("Atlanta", "US", "America/New_York"), ("Philadelphia", "US", "America/New_York"),
        ("Orlando", "US", "America/New_York"), ("Charlotte", "US", "America/New_York"),
        ("Pittsburgh", "US", "America/New_York"), ("Tampa", "US", "America/New_York"),
        ("Ottawa", "CA", "America/Toronto"),
        ("Quebec City", "CA", "America/Toronto"), ("Calgary", "CA", "America/Edmonton"),
        ("Guadalajara", "MX", "America/Mexico_City"),
        // South America
        ("Rio de Janeiro", "BR", "America/Sao_Paulo"), ("Brasília", "BR", "America/Sao_Paulo"),
        ("Salvador", "BR", "America/Bahia"), ("Medellín", "CO", "America/Bogota"),
        ("Cusco", "PE", "America/Lima"), ("Quito", "EC", "America/Guayaquil"),
        ("Valparaíso", "CL", "America/Santiago"),
        // Europe
        ("Manchester", "GB", "Europe/London"), ("Edinburgh", "GB", "Europe/London"),
        ("Glasgow", "GB", "Europe/London"), ("Birmingham", "GB", "Europe/London"),
        ("Liverpool", "GB", "Europe/London"), ("Cardiff", "GB", "Europe/London"),
        ("Belfast", "GB", "Europe/London"), ("Barcelona", "ES", "Europe/Madrid"),
        ("Valencia", "ES", "Europe/Madrid"), ("Seville", "ES", "Europe/Madrid"),
        ("Munich", "DE", "Europe/Berlin"), ("Frankfurt", "DE", "Europe/Berlin"),
        ("Hamburg", "DE", "Europe/Berlin"), ("Cologne", "DE", "Europe/Berlin"),
        ("Milan", "IT", "Europe/Rome"), ("Venice", "IT", "Europe/Rome"),
        ("Florence", "IT", "Europe/Rome"), ("Naples", "IT", "Europe/Rome"),
        ("Geneva", "CH", "Europe/Zurich"), ("Basel", "CH", "Europe/Zurich"),
        ("Bern", "CH", "Europe/Zurich"), ("Lyon", "FR", "Europe/Paris"),
        ("Marseille", "FR", "Europe/Paris"), ("Nice", "FR", "Europe/Paris"),
        ("Rotterdam", "NL", "Europe/Amsterdam"), ("The Hague", "NL", "Europe/Amsterdam"),
        ("Antwerp", "BE", "Europe/Brussels"), ("Porto", "PT", "Europe/Lisbon"),
        ("Gothenburg", "SE", "Europe/Stockholm"), ("Kraków", "PL", "Europe/Warsaw"),
        ("Saint Petersburg", "RU", "Europe/Moscow"), ("Salzburg", "AT", "Europe/Vienna"),
        ("Thessaloniki", "GR", "Europe/Athens"), ("Ankara", "TR", "Europe/Istanbul"),
        // Middle East
        ("Abu Dhabi", "AE", "Asia/Dubai"), ("Sharjah", "AE", "Asia/Dubai"),
        ("Doha", "QA", "Asia/Qatar"), ("Jeddah", "SA", "Asia/Riyadh"),
        ("Mecca", "SA", "Asia/Riyadh"), ("Medina", "SA", "Asia/Riyadh"),
        ("Tel Aviv", "IL", "Asia/Jerusalem"), ("Manama", "BH", "Asia/Bahrain"),
        ("Kuwait City", "KW", "Asia/Kuwait"),
        // South Asia
        ("Mumbai", "IN", "Asia/Kolkata"), ("Delhi", "IN", "Asia/Kolkata"),
        ("New Delhi", "IN", "Asia/Kolkata"), ("Bengaluru", "IN", "Asia/Kolkata"),
        ("Bangalore", "IN", "Asia/Kolkata"), ("Hyderabad", "IN", "Asia/Kolkata"),
        ("Chennai", "IN", "Asia/Kolkata"), ("Pune", "IN", "Asia/Kolkata"),
        ("Ahmedabad", "IN", "Asia/Kolkata"), ("Jaipur", "IN", "Asia/Kolkata"),
        ("Nashik", "IN", "Asia/Kolkata"), ("Nagpur", "IN", "Asia/Kolkata"),
        ("Surat", "IN", "Asia/Kolkata"), ("Lucknow", "IN", "Asia/Kolkata"),
        ("Kochi", "IN", "Asia/Kolkata"), ("Goa", "IN", "Asia/Kolkata"),
        ("Chandigarh", "IN", "Asia/Kolkata"), ("Indore", "IN", "Asia/Kolkata"),
        ("Islamabad", "PK", "Asia/Karachi"), ("Lahore", "PK", "Asia/Karachi"),
        ("Chittagong", "BD", "Asia/Dhaka"),
        // East and South-East Asia
        ("Beijing", "CN", "Asia/Shanghai"), ("Shenzhen", "CN", "Asia/Shanghai"),
        ("Guangzhou", "CN", "Asia/Shanghai"), ("Chengdu", "CN", "Asia/Shanghai"),
        ("Hangzhou", "CN", "Asia/Shanghai"), ("Wuhan", "CN", "Asia/Shanghai"),
        ("Osaka", "JP", "Asia/Tokyo"), ("Kyoto", "JP", "Asia/Tokyo"),
        ("Yokohama", "JP", "Asia/Tokyo"), ("Sapporo", "JP", "Asia/Tokyo"),
        ("Nagoya", "JP", "Asia/Tokyo"), ("Fukuoka", "JP", "Asia/Tokyo"),
        ("Busan", "KR", "Asia/Seoul"), ("Kaohsiung", "TW", "Asia/Taipei"),
        ("Hanoi", "VN", "Asia/Ho_Chi_Minh"), ("Bali", "ID", "Asia/Makassar"),
        ("Surabaya", "ID", "Asia/Jakarta"), ("Bandung", "ID", "Asia/Jakarta"),
        ("Cebu", "PH", "Asia/Manila"), ("Phuket", "TH", "Asia/Bangkok"),
        ("Chiang Mai", "TH", "Asia/Bangkok"), ("Penang", "MY", "Asia/Kuala_Lumpur"),
        ("Astana", "KZ", "Asia/Almaty"),
        // Oceania
        ("Canberra", "AU", "Australia/Sydney"), ("Gold Coast", "AU", "Australia/Brisbane"),
        ("Wellington", "NZ", "Pacific/Auckland"), ("Christchurch", "NZ", "Pacific/Auckland"),
        // Africa
        ("Cape Town", "ZA", "Africa/Johannesburg"), ("Durban", "ZA", "Africa/Johannesburg"),
        ("Pretoria", "ZA", "Africa/Johannesburg"), ("Alexandria", "EG", "Africa/Cairo"),
        ("Marrakesh", "MA", "Africa/Casablanca"), ("Rabat", "MA", "Africa/Casablanca"),
        ("Abuja", "NG", "Africa/Lagos"), ("Mombasa", "KE", "Africa/Nairobi"),
        ("Zanzibar", "TZ", "Africa/Dar_es_Salaam"),
    ]
}
