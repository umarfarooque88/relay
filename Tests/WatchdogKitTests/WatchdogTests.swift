import Foundation
import Testing

@testable import WatchdogKit

private let start = Date(timeIntervalSince1970: 1_000_000)
private let combo = KeyCombo(keyCode: 2, modifiers: KeyCombo.control | KeyCombo.option | KeyCombo.command, display: "⌃⌥⌘D")
private let comboFlags = combo.modifiers | 0x100  // plus a device-dependent bit macOS sets

@Test func gracePeriodLetsTheOwnerWalkAway() {
    var dog = Watchdog()
    dog.arm(now: start, grace: 5)
    do { let held = dog.handle(.press, combo: combo, now: start + 1); #expect(held == false) }
    #expect(dog.state == .arming(until: start + 5))
    dog.tick(now: start + 5)
    #expect(dog.state == .armed)
}

@Test func anyTouchRingsAndIsHeldBack() {
    for input: WatchdogInput in [.press, .keyDown(code: 0, flags: 0), .keyDown(code: 2, flags: KeyCombo.command)] {
        var dog = Watchdog()
        dog.arm(now: start, grace: 0)
        do { let held = dog.handle(input, combo: combo, now: start); #expect(held) }
        #expect(dog.state == .ringing)
    }
}

@Test func smallJiggleIsIgnoredButRealMovementRings() {
    var dog = Watchdog()
    dog.arm(now: start, grace: 0)
    do { let held = dog.handle(.move(5), combo: combo, now: start); #expect(held) }
    #expect(dog.state == .armed)
    _ = dog.handle(.move(Watchdog.moveThreshold), combo: combo, now: start)
    #expect(dog.state == .ringing)
}

@Test func jitterSpreadOverTimeNeverAddsUp() {
    var dog = Watchdog()
    dog.arm(now: start, grace: 0)
    for minute in 0..<60 { _ = dog.handle(.move(2), combo: combo, now: start + Double(minute) * 60) }
    #expect(dog.state == .armed)
}

@Test func modifiersAloneNeverRingSoTheComboCanBeTypedSilently() {
    var dog = Watchdog()
    dog.arm(now: start, grace: 0)
    do { let held = dog.handle(.quiet, combo: combo, now: start); #expect(held) }
    #expect(dog.state == .armed)
    do { let held = dog.handle(.keyDown(code: 2, flags: comboFlags), combo: combo, now: start); #expect(held) }
    #expect(dog.state == .off)
}

@Test func onlyTheComboStopsTheRinging() {
    var dog = Watchdog()
    dog.arm(now: start, grace: 0)
    _ = dog.handle(.press, combo: combo, now: start)
    do { let held = dog.handle(.keyDown(code: 3, flags: comboFlags), combo: combo, now: start); #expect(held) }
    #expect(dog.state == .ringing)
    do { let held = dog.handle(.keyDown(code: 2, flags: comboFlags | KeyCombo.shift), combo: combo, now: start); #expect(held) }
    #expect(dog.state == .ringing)
    _ = dog.handle(.keyDown(code: 2, flags: comboFlags), combo: combo, now: start)
    #expect(dog.state == .off)
    // Off, nothing is held back.
    do { let held = dog.handle(.press, combo: combo, now: start); #expect(held == false) }
}

@Test func settingsSavedBeforeTheVolumeKeepTheirComboAndRingAtFullVolume() throws {
    let old = #"{"combo":{"keyCode":2,"modifiers":1835008,"display":"⌃⌥⌘D"},"sound":"siren","grace":10}"#
    let settings = try JSONDecoder().decode(WatchdogSettings.self, from: Data(old.utf8))
    #expect(settings.combo == combo)
    #expect(settings.sound == .siren)
    #expect(settings.grace == 10)
    #expect(settings.volume == 1)
    #expect(settings.style == "relay")
    var changed = settings
    changed.volume = 0.4
    changed.style = "lamp"
    let again = try JSONDecoder().decode(WatchdogSettings.self, from: JSONEncoder().encode(changed))
    #expect(again == changed)
}

@Test func aComboNeedsAModifierOtherThanShift() {
    #expect(KeyCombo(keyCode: 2, modifiers: KeyCombo.shift, display: "⇧D").isUsable == false)
    #expect(combo.isUsable)
}
