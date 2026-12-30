import Foundation
import Testing

@testable import MemoryKit

@Test func processorSharesComeFromTheTimeInBetween() throws {
    let before = CPUTicks(user: 100, system: 50, idle: 1000, nice: 10)
    let after = CPUTicks(user: 140, system: 70, idle: 1030, nice: 20)
    let shares = try #require(after.shares(since: before))
    #expect(shares.user == 0.5)
    #expect(shares.system == 0.2)
    #expect(before.shares(since: before) == nil)
}

@Test func processorCountersMayWrapAround() throws {
    let before = CPUTicks(user: .max - 9, system: 0, idle: 0, nice: 0)
    let after = CPUTicks(user: 40, system: 0, idle: 50, nice: 0)
    let shares = try #require(after.shares(since: before))
    #expect(shares.user == 0.5)
}

@Test func processorLevelsFollowUse() {
    func level(_ user: Double, _ system: Double) -> PressureLevel {
        CPUSnapshot(user: user, system: system, load: 1, cores: 8).level
    }
    #expect(level(0.40, 0.20) == .normal)
    #expect(level(0.55, 0.20) == .warning)
    #expect(level(0.75, 0.20) == .critical)
}

@Test func aProcessorLevelIsKeptUntilUseFallsWellBelowIt() {
    var reading = CPUSnapshot(user: 0.68, system: 0, load: 1, cores: 8)
    #expect(reading.level == .normal)
    reading.previousLevel = .warning
    #expect(reading.level == .warning)
    reading.user = 0.87
    #expect(reading.level == .warning)
    reading.previousLevel = .critical
    #expect(reading.level == .critical)
    reading.user = 0.60
    #expect(reading.level == .normal)
}

@Test func theSamplerReadsTheProcessor() throws {
    var sampler = CPUSampler()
    let first = sampler.sample()
    #expect(first == nil)
    Thread.sleep(forTimeInterval: 0.3)
    let second = sampler.sample()
    let reading = try #require(second)
    #expect((0...1).contains(reading.usage))
    #expect(reading.cores == ProcessInfo.processInfo.activeProcessorCount)
    #expect(reading.load > 0)
}
