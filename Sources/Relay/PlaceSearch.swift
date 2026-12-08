import ClockKit
import Foundation
import MapKit
import Observation

/// Finds the place the user is typing. The built-in catalog answers at once and without a
/// connection; a moment after the typing stops, Apple Maps is asked too, which knows every
/// city and which time zone it keeps.
@MainActor
@Observable
final class PlaceSearch {
    var query = "" {
        didSet { if query != oldValue { update() } }
    }

    private(set) var results: [Place] = PlaceCatalog.shared.suggestions()
    /// True while Maps is being asked.
    private(set) var isLookingUp = false

    @ObservationIgnored private var lookup: Task<Void, Never>?

    func reset() {
        query = ""
    }

    private func update() {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        results = PlaceCatalog.shared.search(typed)
        lookup?.cancel()
        // Too short to mean a city yet; and offsets ("utc+5:30") are not places to look up.
        guard typed.count >= 3, !typed.contains(where: { $0.isNumber || $0 == "+" || $0 == "/" }) else {
            isLookingUp = false
            return
        }
        isLookingUp = true
        lookup = Task { [weak self] in
            // Wait for a pause in the typing rather than asking on every letter.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let found = await Self.lookUp(typed)
            guard !Task.isCancelled, let self else { return }
            self.results = Self.merge(found, into: self.results, typed: typed)
            self.isLookingUp = false
        }
    }

    /// What Maps found goes after the catalog's own matches for the name as typed, and before
    /// its looser ones (places merely in a country of that name, say).
    static func merge(_ found: [Place], into local: [Place], typed: String) -> [Place] {
        let folded = PlaceCatalog.fold(typed)
        func key(_ place: Place) -> String {
            "\(PlaceCatalog.fold(place.name))|\(place.timeZone.secondsFromGMT())"
        }
        // The same city on the same time is the catalog's entry again.
        let known = Set(local.map(key))
        var fresh: [Place] = []
        for place in found where !known.contains(key(place)) && !fresh.contains(place) {
            fresh.append(place)
        }
        let close = local.prefix { PlaceCatalog.fold($0.name).hasPrefix(folded) }
        return Array(close) + fresh + Array(local.dropFirst(close.count))
    }

    private static func lookUp(_ text: String) async -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = .address
        request.addressFilter = MKAddressFilter(including: [.locality, .administrativeArea, .country])
        // Fails without a connection, in which case the catalog's answers stand alone.
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }

        var places: [Place] = []
        for item in response.mapItems.prefix(8) {
            guard let zone = item.timeZone, let name = item.name, !name.isEmpty else { continue }
            // "Pune, Maharashtra" and "India" become the region "Maharashtra, India".
            var region = item.addressRepresentations?.cityWithContext ?? ""
            if region.hasPrefix(name) {
                region = String(region.dropFirst(name.count)).trimmingCharacters(in: CharacterSet(charactersIn: ", "))
            }
            if let country = item.addressRepresentations?.regionName, !region.contains(country), country != name {
                region = region.isEmpty ? country : "\(region), \(country)"
            }
            places.append(Place(name: name, region: region, timeZoneID: zone.identifier))
        }
        return places
    }
}
