import AVFoundation
import AppKit
import Carbon.HIToolbox
import CoreAudio
import Observation
import SwiftUI
import UniformTypeIdentifiers
import WatchdogKit

/// Watchdog guards the Mac while its owner is away. Armed, it holds back every key, click
/// and movement from the rest of the Mac; the first touch sets off a loud alarm on the
/// built-in speakers and covers every screen, until the owner's combo is typed.
@MainActor
@Observable
final class WatchdogModel {
    private static let defaultsKey = "watchdog"

    var settings: WatchdogSettings {
        didSet {
            guard settings != oldValue else { return }
            if let data = try? JSONEncoder().encode(settings) { defaults?.set(data, forKey: Self.defaultsKey) }
        }
    }
    private(set) var state: WatchdogState = .off
    /// Kept to the quarter second while arming, for the countdown.
    private(set) var now = Date()
    private(set) var isRecording = false
    /// Set while the file chooser is open, so the panel does not put itself away under it.
    private(set) var isChoosingFile = false
    /// Why the last thing asked for could not be done.
    var problem: String?

    var secondsLeft: Int {
        guard case .arming(let until) = state else { return 0 }
        return max(1, Int(until.timeIntervalSince(now).rounded(.up)))
    }

    @ObservationIgnored private var dog = Watchdog()
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let alarm = Alarm()
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var tapSource: CFRunLoopSource?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var awake: NSObjectProtocol?
    @ObservationIgnored private var covers: [NSWindow] = []
    @ObservationIgnored private var recorder: Any?
    @ObservationIgnored private var previewEnd: DispatchWorkItem?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        settings =
            defaults?.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode(WatchdogSettings.self, from: $0) }
            ?? WatchdogSettings()
        // Relay was stopped mid-alarm: give the speakers back their volume.
        if defaults != nil { Alarm.restoreSavedVolume() }
    }

    // MARK: Arming

    func arm() {
        problem = nil
        stopRecording()
        guard state == .off else { return }
        guard settings.combo?.isUsable == true else {
            problem = "Record an unlock combo first."
            return
        }
        guard DockLocator.isTrusted else {
            problem = "Watchdog needs Relay's Accessibility access to watch the keyboard and mouse."
            return
        }
        // Secure input keeps keystrokes from every app, Watchdog included: the combo
        // could not be typed, and the Mac would be locked out until restarted.
        guard !IsSecureEventInputEnabled() else {
            problem = "A password field has the keyboard, which would hide your combo from Watchdog. Close it and try again."
            return
        }
        guard startTap() else {
            problem = "macOS would not let Watchdog watch the keyboard and mouse."
            return
        }
        stopPreview()
        dog.arm(now: Date(), grace: TimeInterval(settings.grace))
        now = Date()
        // Asleep, it could not hear anyone; the display may still go dark.
        awake = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Watchdog is armed")
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        sync()
    }

    private func tick() {
        now = Date()
        dog.tick(now: now)
        sync()
        // The volume keys are held back too, but nothing else may turn it down either.
        if state == .ringing { alarm.keepLoud() }
    }

    private func sync() {
        guard dog.state != state else { return }
        state = dog.state
        // Often called from inside the event tap, which must answer quickly and cannot take
        // itself apart: the heavy work waits for the next turn of the main queue.
        switch state {
        case .ringing: DispatchQueue.main.async { [weak self] in self?.ring() }
        case .off: DispatchQueue.main.async { [weak self] in self?.standDown() }
        case .arming, .armed: break
        }
    }

    private func ring() {
        guard state == .ringing else { return }
        alarm.start(settings, loud: true)
        covers = NSScreen.screens.map(Self.cover)
        // Kiosk mode only holds while Relay is the active app.
        NSApp.activate()
        NSApp.presentationOptions = [
            .hideDock, .disableProcessSwitching, .disableForceQuit, .disableSessionTermination, .disableHideApplication,
        ]
    }

    private func standDown() {
        stopTap()
        timer?.invalidate()
        timer = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        alarm.stop()
        covers.forEach { $0.orderOut(nil) }
        covers = []
        NSApp.presentationOptions = []
    }

    private static func cover(for screen: NSScreen) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.contentView = NSHostingView(rootView: WatchdogCover())
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        return window
    }

    // MARK: Watching

    private func startTap() -> Bool {
        guard tap == nil else { return true }
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: .max, callback: watchdogTap,
                userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        tapSource = source
        return true
    }

    private func stopTap() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
    }

    /// Returns whether the event is to be kept from the rest of the Mac.
    fileprivate func handle(_ type: UInt32, _ event: CGEvent) -> Bool {
        if type == CGEventType.tapDisabledByTimeout.rawValue || type == CGEventType.tapDisabledByUserInput.rawValue {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let input: WatchdogInput
        switch CGEventType(rawValue: type) {
        case .keyDown?:
            input = .keyDown(
                code: UInt16(event.getIntegerValueField(.keyboardEventKeycode)), flags: UInt(event.flags.rawValue))
        case .keyUp?:
            input = .keyUp(code: UInt16(event.getIntegerValueField(.keyboardEventKeycode)))
        case .flagsChanged?:
            input = .modifiers(flags: UInt(event.flags.rawValue))
        case .mouseMoved?, .leftMouseDragged?, .rightMouseDragged?, .otherMouseDragged?:
            input = .move(
                hypot(event.getDoubleValueField(.mouseEventDeltaX), event.getDoubleValueField(.mouseEventDeltaY)))
        case .leftMouseDown?, .rightMouseDown?, .otherMouseDown?, .scrollWheel?:
            input = .press
        default:
            // A system-defined event (14) of subtype 8 is a media or volume key; 29 to 32
            // are trackpad gestures. Anything else is held back without counting.
            let isMediaKey = type == 14 && NSEvent(cgEvent: event)?.subtype.rawValue == 8
            input = isMediaKey || (29...32).contains(type) ? .press : .quiet
        }
        let held = dog.handle(input, combo: settings.combo, now: Date())
        sync()
        return held
    }

    // MARK: Settings

    func record() {
        stopRecording()
        problem = nil
        isRecording = true
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.recorded(event) }
            return nil
        }
    }

    private func recorded(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == UInt16(kVK_Escape), flags.isEmpty { return stopRecording() }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: UInt(flags.rawValue), display: Self.display(event))
        guard combo.isUsable else {
            problem = "Hold ⌃, ⌥ or ⌘ with the key."
            return
        }
        settings.combo = combo
        problem = nil
        stopRecording()
    }

    func stopRecording() {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        isRecording = false
    }

    /// "⌃⌥⌘D", in the order macOS menus show modifiers.
    private static func display(_ event: NSEvent) -> String {
        let flags = event.modifierFlags
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        let key = event.charactersIgnoringModifiers?.uppercased() ?? ""
        let printable = key.unicodeScalars.first.map { $0.value > 0x20 && $0.value < 0xF700 } ?? false
        return text + (printable ? key : event.keyCode == UInt16(kVK_Space) ? "Space" : "Key \(event.keyCode)")
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.message = "Choose a sound for Watchdog's alarm"
        isChoosingFile = true
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url {
            settings.filePath = url.path
            settings.sound = .file
        } else if settings.filePath == nil {
            settings.sound = .buzzer
        }
        isChoosingFile = false
    }

    /// Two seconds of the alarm at the Mac's own volume, on its usual output.
    func preview() {
        guard state == .off else { return }
        stopPreview()
        alarm.start(settings, loud: false)
        let end = DispatchWorkItem { [weak self] in self?.stopPreview() }
        previewEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: end)
    }

    private func stopPreview() {
        previewEnd?.cancel()
        previewEnd = nil
        if state == .off { alarm.stop() }
    }
}

/// Called on the main run loop, which the tap's source is added to.
private func watchdogTap(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, info: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let info else { return Unmanaged.passUnretained(event) }
    let raw = type.rawValue
    // Only ever touched on the main thread, which this runs on.
    nonisolated(unsafe) let model = info
    nonisolated(unsafe) let unsafeEvent = event
    let held = MainActor.assumeIsolated {
        Unmanaged<WatchdogModel>.fromOpaque(model).takeUnretainedValue().handle(raw, unsafeEvent)
    }
    return held ? nil : Unmanaged.passUnretained(event)
}

/// What anyone who touches the Mac sees, on every screen.
struct WatchdogCover: View {
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield.fill").font(.system(size: 96))
            Text("This Mac is protected by Watchdog").font(.system(size: 34, weight: .bold, design: .rounded))
            Text("Only its owner can stop the alarm.").font(.title2).foregroundStyle(.white.opacity(0.75))
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.55, green: 0, blue: 0))
    }
}

// MARK: The alarm

/// A sound on a loop. Played loud, it goes to the built-in speakers whatever else is
/// plugged in, at full volume and unmuted, and their own volume is given back after.
@MainActor
final class Alarm {
    private static let savedKey = "watchdog.savedVolume"
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var speakers: AudioObjectID?
    private var volume = 1.0

    init() {
        engine.attach(player)
    }

    func start(_ settings: WatchdogSettings, loud: Bool) {
        stop()
        volume = settings.volume
        let buffer = Self.buffer(for: settings)
        speakers = loud ? Speakers.builtIn : nil
        if let device = speakers ?? Speakers.defaultOutput {
            try? engine.outputNode.auAudioUnit.setDeviceID(device)
        }
        if let speakers {
            // Saved where a restart of Relay finds it, in case it is stopped mid-alarm.
            if UserDefaults.standard.data(forKey: Self.savedKey) == nil,
                let data = try? JSONEncoder().encode(Speakers.level(of: speakers))
            {
                UserDefaults.standard.set(data, forKey: Self.savedKey)
            }
            Speakers.makeLoud(speakers, volume: volume)
        }
        engine.connect(player, to: engine.mainMixerNode, format: buffer.format)
        guard (try? engine.start()) != nil else { return }
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
    }

    func keepLoud() {
        if let speakers { Speakers.makeLoud(speakers, volume: volume) }
    }

    func stop() {
        player.stop()
        engine.stop()
        if speakers != nil { Self.restoreSavedVolume() }
        speakers = nil
    }

    static func restoreSavedVolume() {
        guard let data = UserDefaults.standard.data(forKey: savedKey) else { return }
        if let level = try? JSONDecoder().decode(Speakers.Level.self, from: data), let speakers = Speakers.builtIn {
            Speakers.set(level, on: speakers)
        }
        UserDefaults.standard.removeObject(forKey: savedKey)
    }

    /// The user's file, or else one of the sounds made here; two seconds that loop seamlessly.
    private static func buffer(for settings: WatchdogSettings) -> AVAudioPCMBuffer {
        if settings.sound == .file, let path = settings.filePath,
            let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
            (try? file.read(into: buffer)) != nil, buffer.frameLength > 0
        {
            return buffer
        }
        return synthesize(settings.sound == .file ? .buzzer : settings.sound)
    }

    static func synthesize(_ sound: WatchdogSettings.Sound) -> AVAudioPCMBuffer {
        let rate = 44_100.0
        let count = AVAudioFrameCount(rate * 2)
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buffer.frameLength = count
        let samples = buffer.floatChannelData![0]
        var phase = 0.0
        for index in 0..<Int(count) {
            let t = Double(index) / rate
            var frequency: Double
            var gain = 1.0
            var wave: Double
            switch sound {
            case .buzzer, .file:
                // A harsh square wave, four tenths on and one off.
                frequency = 180
                gain = t.truncatingRemainder(dividingBy: 0.5) < 0.4 ? 1 : 0
                wave = phase < 0.5 ? 1 : -1
            case .siren:
                // One rise and fall over the two seconds.
                frequency = 950 - 400 * cos(2 * .pi * t / 2)
                wave = sin(2 * .pi * phase)
            case .klaxon:
                let step = t.truncatingRemainder(dividingBy: 0.5)
                frequency = 300 + 1000 * step
                gain = step < 0.4 ? 1 : 0
                wave = 2 * phase - 1
            case .bell:
                // Eight strikes a second, each dying away.
                frequency = 1400
                gain = exp(-t.truncatingRemainder(dividingBy: 0.125) * 30)
                wave = 0.75 * sin(2 * .pi * phase) + 0.25 * sin(2 * .pi * 2.76 * phase)
            }
            phase += frequency / rate
            phase -= phase.rounded(.down)
            samples[index] = Float(0.8 * gain * wave)
        }
        return buffer
    }
}

/// The Mac's output devices, through Core Audio.
enum Speakers {
    /// Volume and mute by channel (0 is the device as a whole), as found.
    struct Level: Codable {
        var volumes: [UInt32: Float32] = [:]
        var mutes: [UInt32: UInt32] = [:]
    }

    /// The speakers built into the Mac. On Apple silicon a headphone jack is a built-in
    /// device of its own, so the speakers are found by name and the jack is passed over.
    static var builtIn: AudioObjectID? {
        let builtIns = devices().filter { device in
            var transport: UInt32 = 0
            return get(device, kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal, into: &transport)
                && transport == kAudioDeviceTransportTypeBuiltIn && hasOutput(device)
        }
        return builtIns.first { uid(of: $0) == "BuiltInSpeakerDevice" }
            ?? builtIns.first { !(uid(of: $0)?.localizedCaseInsensitiveContains("headphone") ?? false) }
    }

    private static func uid(of device: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }

    static var defaultOutput: AudioObjectID? {
        var device = AudioObjectID(0)
        let found = get(
            AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
            scope: kAudioObjectPropertyScopeGlobal, into: &device)
        return found && device != 0 ? device : nil
    }

    static func level(of device: AudioObjectID) -> Level {
        var level = Level()
        for channel: UInt32 in [0, 1, 2] {
            var volume: Float32 = 0
            if get(device, kAudioDevicePropertyVolumeScalar, channel: channel, into: &volume) { level.volumes[channel] = volume }
            var mute: UInt32 = 0
            if get(device, kAudioDevicePropertyMute, channel: channel, into: &mute) { level.mutes[channel] = mute }
        }
        return level
    }

    static func set(_ level: Level, on device: AudioObjectID) {
        for (channel, volume) in level.volumes { set(device, kAudioDevicePropertyVolumeScalar, channel: channel, to: volume) }
        for (channel, mute) in level.mutes { set(device, kAudioDevicePropertyMute, channel: channel, to: mute) }
    }

    static func makeLoud(_ device: AudioObjectID, volume: Double) {
        let current = level(of: device)
        set(
            Level(volumes: current.volumes.mapValues { _ in Float32(volume) }, mutes: current.mutes.mapValues { _ in 0 }),
            on: device)
    }

    private static func devices() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices
    }

    private static func hasOutput(_ device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func get<T: BitwiseCopyable>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput, channel: UInt32 = 0, into value: inout T
    ) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: channel)
        guard AudioObjectHasProperty(object, &address) else { return false }
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }

    private static func set<T: BitwiseCopyable>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, channel: UInt32, to value: T) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: channel)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &address),
            AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue
        else { return }
        var value = value
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }
}
