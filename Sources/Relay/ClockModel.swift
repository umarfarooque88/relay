import AppKit
import ClockKit
import Observation

/// The clock: what the user has chosen for it, and the time in their chosen zone, kept to
/// the second.
@MainActor
@Observable
final class ClockModel {
    private static let defaultsKey = "clock"

    /// Saved as soon as it changes.
    var settings: ClockSettings {
        didSet {
            guard settings != oldValue else { return }
            save()
            refresh()
        }
    }

    /// The time for views that follow the model through observation (the gallery). It only
    /// moves on every second while `isWatched` is set; otherwise once a minute, so that a
    /// closed gallery costs nothing.
    private(set) var displayed: ClockReading

    /// Set while the gallery is on screen.
    var isWatched = false {
        didSet { if isWatched { displayed = reading } }
    }

    /// The time to the second, for the Dock tile, which is told through `onChange`.
    @ObservationIgnored private(set) var reading: ClockReading
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Where the settings are kept; nil for a clock that is only being drawn for a picture.
    @ObservationIgnored private let defaults: UserDefaults?

    var face: WatchFace { WatchFaces.face(id: settings.faceID) }

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        let saved = defaults?.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(ClockSettings.self, from: $0) }
        let settings =
            saved
            ?? ClockSettings(
                faceID: WatchFaces.fallback.id,
                place: PlaceCatalog.shared.place(forTimeZoneID: TimeZone.current.identifier),
                uses24Hour: ClockSettings.localeUses24Hour())
        self.settings = settings
        let now = ClockReading(date: Date(), timeZone: settings.place.timeZone)
        reading = now
        displayed = now
    }

    func start() {
        guard timer == nil else { return }
        schedule()
        // The clock being set, or the Mac waking, leaves the timer out of step with the second.
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        for (source, name) in [
            (center, NSNotification.Name.NSSystemClockDidChange),
            (center, NSNotification.Name.NSSystemTimeZoneDidChange),
            (workspace, NSWorkspace.didWakeNotification),
        ] {
            observers.append(
                source.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.schedule() }
                })
        }
    }

    /// Ticks on the second, not merely once a second, so the face changes when the time does.
    private func schedule() {
        timer?.invalidate()
        refresh()
        let nextSecond = Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down) + 1)
        let timer = Timer(fire: nextSecond, interval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.02
        // .common keeps the clock running while a menu is open or the bar is dragged.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refresh() {
        // A few milliseconds are added so that a tick landing a hair early still reads the new second.
        let now = ClockReading(date: Date().addingTimeInterval(0.01), timeZone: settings.place.timeZone)
        reading = now
        var toTheMinute = now
        toTheMinute.second = displayed.second
        if isWatched ? displayed != now : displayed != toTheMinute { displayed = now }
        onChange?()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults?.set(data, forKey: Self.defaultsKey)
    }
}
