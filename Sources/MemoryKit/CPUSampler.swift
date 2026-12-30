import Darwin

/// Processor use over a short stretch of time, as shares of all cores together (0...1).
public struct CPUSnapshot: Sendable, Equatable {
    /// Time spent in programs, including those running at low priority.
    public var user: Double
    /// Time spent in the kernel on their behalf.
    public var system: Double
    /// How many threads were running or waiting for a core, averaged over the last minute.
    public var load: Double
    public var cores: Int

    /// The share of processor time in use: Activity Monitor's User + System.
    public var usage: Double { min(user + system, 1) }

    /// The level of the reading before this one.
    public var previousLevel = PressureLevel.normal

    /// macOS has no processor equivalent of its memory pressure level, so these limits are
    /// Relay's own: busy from 70%, and at its limit from 90%. A level once reached is kept
    /// until use falls five points below its limit, so that it does not flicker.
    public var level: PressureLevel {
        if usage >= (previousLevel == .critical ? 0.85 : 0.90) { return .critical }
        return usage >= (previousLevel == .normal ? 0.70 : 0.65) ? .warning : .normal
    }

    public init(user: Double, system: Double, load: Double, cores: Int) {
        self.user = user
        self.system = system
        self.load = load
        self.cores = cores
    }
}

/// The kernel's running count of processor time since startup, summed over all cores.
/// The counters are 32 bits wide and wrap around, which the subtraction below allows for.
public struct CPUTicks: Sendable, Equatable {
    public var user: UInt32
    public var system: UInt32
    public var idle: UInt32
    public var nice: UInt32

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    /// Shares of the time since `earlier`, or nil if no time has been counted in between.
    public func shares(since earlier: CPUTicks) -> (user: Double, system: Double)? {
        let user = Double(self.user &- earlier.user) + Double(nice &- earlier.nice)
        let system = Double(self.system &- earlier.system)
        let total = user + system + Double(idle &- earlier.idle)
        guard total > 0 else { return nil }
        return (user / total, system / total)
    }
}

/// Reads processor use from the kernel. Use is only defined over time, so each reading
/// covers the last few samples: long enough to be steady, short enough to feel live.
public struct CPUSampler: Sendable {
    private let host = mach_host_self()
    private let window: Int
    private var recent: [CPUTicks] = []
    private let cores: Int
    private var level = PressureLevel.normal

    /// `window` is how many sampling intervals each reading spans.
    public init(window: Int = 4) {
        precondition(window > 0)
        self.window = window
        cores = Int(MemorySampler.sysctl("hw.logicalcpu", Int32(0)) ?? 0)
    }

    /// Nil on the first call, which has nothing to compare with, or if the kernel refuses.
    public mutating func sample() -> CPUSnapshot? {
        guard let ticks = readTicks() else { return nil }
        defer {
            recent.append(ticks)
            if recent.count > window { recent.removeFirst() }
        }
        guard let oldest = recent.first, let shares = ticks.shares(since: oldest) else { return nil }
        var averages = [Double](repeating: 0, count: 3)
        let load = getloadavg(&averages, 3) > 0 ? averages[0] : 0
        var snapshot = CPUSnapshot(user: shares.user, system: shares.system, load: load, cores: cores)
        snapshot.previousLevel = level
        level = snapshot.level
        return snapshot
    }

    private func readTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // In the order of CPU_STATE_USER, _SYSTEM, _IDLE, _NICE.
        let ticks = info.cpu_ticks
        return CPUTicks(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }
}
