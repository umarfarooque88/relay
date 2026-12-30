import Foundation

/// The keys that turn Watchdog off: one key and the modifiers held with it, as macOS
/// reports them. The bits are the same in `NSEvent.ModifierFlags` and `CGEventFlags`.
public struct KeyCombo: Codable, Equatable, Sendable {
    public static let shift: UInt = 1 << 17
    public static let control: UInt = 1 << 18
    public static let option: UInt = 1 << 19
    public static let command: UInt = 1 << 20
    static let mask = shift | control | option | command

    public var keyCode: UInt16
    public var modifiers: UInt
    /// "⌃⌥⌘D", for showing.
    public var display: String

    public init(keyCode: UInt16, modifiers: UInt, display: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.mask
        self.display = display
    }

    /// At least one of ⌃ ⌥ ⌘, so that ordinary typing can never be the combo.
    public var isUsable: Bool { modifiers & (Self.control | Self.option | Self.command) != 0 }

    public func matches(keyCode: UInt16, flags: UInt) -> Bool {
        keyCode == self.keyCode && flags & Self.mask == modifiers
    }
}

/// What the user chooses about Watchdog.
public struct WatchdogSettings: Codable, Equatable, Sendable {
    public enum Sound: String, Codable, CaseIterable, Sendable {
        case buzzer, siren, klaxon, bell, file
    }

    public var combo: KeyCombo?
    public var sound: Sound = .buzzer
    /// The user's own sound, when `sound` is `.file`.
    public var filePath: String?
    /// Seconds between arming and watching, to step away from the Mac.
    public var grace: Int = 5
    /// How loud the built-in speakers are set while the alarm rings, from 0.1 to 1.
    public var volume: Double = 1
    /// How the tile in the Dock is drawn.
    public var style: String = "relay"

    public init() {}

    // Settings saved by an earlier Relay lack the newer keys; they keep their defaults.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        combo = try values.decodeIfPresent(KeyCombo.self, forKey: .combo)
        sound = try values.decodeIfPresent(Sound.self, forKey: .sound) ?? .buzzer
        filePath = try values.decodeIfPresent(String.self, forKey: .filePath)
        grace = try values.decodeIfPresent(Int.self, forKey: .grace) ?? 5
        volume = min(max(try values.decodeIfPresent(Double.self, forKey: .volume) ?? 1, 0.1), 1)
        style = try values.decodeIfPresent(String.self, forKey: .style) ?? "relay"
    }
}

public enum WatchdogState: Equatable, Sendable {
    case off
    /// Counting down to `armed`; the Mac can still be used.
    case arming(until: Date)
    /// Watching, silently. All input is held back from the rest of the Mac.
    case armed
    /// Someone touched it. Only the combo stops it.
    case ringing
}

/// One input event, as far as Watchdog cares.
public enum WatchdogInput: Sendable {
    case keyDown(code: UInt16, flags: UInt)
    case keyUp(code: UInt16)
    /// A modifier key went down or up; `flags` are the ones now held.
    case modifiers(flags: UInt)
    /// The pointer moved this far, in points.
    case move(Double)
    /// A click, a scroll, a gesture, a media key.
    case press
    /// Anything else: held back, but nobody is caught by it.
    case quiet
}

public struct Watchdog: Sendable {
    /// ponytail: a fixed travel threshold so a bumped desk does not set it off; make it a
    /// setting if real mice prove twitchier than this.
    public static let moveThreshold = 12.0

    public private(set) var state: WatchdogState = .off
    private var moved = 0.0
    private var lastMove = Date.distantPast
    /// Keys down now, other than modifiers.
    private var held: Set<UInt16> = []
    private var modifiersHeld = false
    /// A wrong key went down since every key was last let go. The combo only counts typed
    /// cleanly, so mashing the keyboard around it never stops the alarm.
    private var spoiled = false

    public init() {}

    public mutating func arm(now: Date, grace: TimeInterval) {
        state = grace > 0 ? .arming(until: now + grace) : .armed
        moved = 0
        held = []
        modifiersHeld = false
        spoiled = false
    }

    public mutating func disarm() { state = .off }

    /// Moves on from arming to armed once the grace period is over.
    public mutating func tick(now: Date) {
        if case .arming(let until) = state, now >= until {
            state = .armed
            moved = 0
        }
    }

    /// Takes in one event and returns whether it should be kept from the rest of the Mac.
    public mutating func handle(_ input: WatchdogInput, combo: KeyCombo?, now: Date) -> Bool {
        tick(now: now)
        if state != .off, follow(input, combo: combo) {
            state = .off
            return true
        }
        switch state {
        case .off, .arming: return false
        case .ringing: return true
        case .armed:
            switch input {
            case .quiet, .keyUp, .modifiers: break
            case .move(let distance):
                // Only movement in one go counts: sensor jitter spread over hours never adds up.
                if now.timeIntervalSince(lastMove) > 1 { moved = 0 }
                lastMove = now
                moved += distance
                if moved >= Self.moveThreshold { state = .ringing }
            case .keyDown, .press: state = .ringing
            }
            return true
        }
    }

    /// Keeps track of the keys held, and returns whether this is the combo typed cleanly:
    /// its key going down with exactly its modifiers, no other key held, and no wrong key
    /// pressed since everything was last let go.
    private mutating func follow(_ input: WatchdogInput, combo: KeyCombo?) -> Bool {
        switch input {
        case .keyDown(let code, let flags):
            let isClean = !spoiled && held.isEmpty && combo?.matches(keyCode: code, flags: flags) == true
            held.insert(code)
            if !isClean { spoiled = true }
            return isClean
        case .keyUp(let code):
            held.remove(code)
        case .modifiers(let flags):
            modifiersHeld = flags & KeyCombo.mask != 0
        case .move, .press, .quiet:
            return false
        }
        if held.isEmpty, !modifiersHeld { spoiled = false }
        return false
    }
}
