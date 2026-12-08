import Foundation

/// One thing GitHub runs against a pull request: an Actions job, another app's check, or a
/// commit status.
public struct Check: Hashable, Sendable, Identifiable {
    public enum State: Hashable, Sendable {
        case queued, running, passed, failed, skipped

        public var isFinished: Bool { self == .passed || self == .failed || self == .skipped }

        /// A check run's status and conclusion, in GitHub's words.
        init(status: String, conclusion: String?) {
            switch (status, conclusion) {
            case ("COMPLETED", "SUCCESS"), ("COMPLETED", "NEUTRAL"): self = .passed
            case ("COMPLETED", "SKIPPED"): self = .skipped
            // Failed, timed out, cancelled, stale, or a conclusion newer than this code:
            // each is something to go and look at.
            case ("COMPLETED", _): self = .failed
            case ("IN_PROGRESS", _): self = .running
            default: self = .queued
            }
        }

        /// A commit status's one-word state, in GitHub's words.
        init(commitStatus: String) {
            switch commitStatus {
            case "SUCCESS": self = .passed
            case "FAILURE", "ERROR": self = .failed
            // Whoever posted it is working on it.
            case "PENDING": self = .running
            default: self = .queued
            }
        }
    }

    public var id: String
    /// "build"
    public var name: String
    /// "CI"; empty for a check that does not come from a workflow.
    public var workflow: String
    public var state: State
    public var startedAt: Date?
    public var completedAt: Date?
    /// The check's own page.
    public var url: URL?

    public init(
        id: String, name: String, workflow: String, state: State, startedAt: Date? = nil,
        completedAt: Date? = nil, url: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.workflow = workflow
        self.state = state
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.url = url
    }

    /// How long the check has taken, or took. Nil for one that never ran.
    public func duration(at now: Date) -> TimeInterval? {
        span(until: now).map { $0.upperBound.timeIntervalSince($0.lowerBound) }
    }

    /// The stretch of time the check was waiting or running, up to `now` if it still is.
    func span(until now: Date) -> ClosedRange<Date>? {
        guard state != .skipped, let startedAt else { return nil }
        let end = state.isFinished ? (completedAt ?? startedAt) : now
        // GitHub's clock and this Mac's need not agree, and a skipped or instant check can
        // be stamped as ending before it began.
        return startedAt...max(startedAt, end)
    }
}

/// An open pull request and the checks on its newest commit.
public struct PullRequest: Hashable, Sendable, Identifiable {
    public enum State: Hashable, Sendable {
        /// No checks, or none that ran.
        case none
        case running, passed, failed
    }

    public var id: String
    public var number: Int
    public var title: String
    /// "acme/rocket"
    public var repository: String
    public var branch: String
    public var url: URL?
    public var isDraft: Bool
    public var checks: [Check]
    /// GitHub's own summary says it is still waiting, which it can be for a check that has
    /// yet to appear in the list.
    public var rollupIsPending: Bool
    /// GitHub's own summary says something failed, which it can know of a check beyond
    /// the first hundred, the most that are asked for.
    public var rollupIsFailing: Bool
    /// Who opened it, by their GitHub name; empty if GitHub did not say.
    public var author = ""
    /// Whether the signed-in user opened it. Other people's are shown too, after the user's own.
    public var isMine = true

    public init(
        id: String, number: Int, title: String, repository: String, branch: String, url: URL? = nil,
        isDraft: Bool = false, checks: [Check], rollupIsPending: Bool = false, rollupIsFailing: Bool = false
    ) {
        self.rollupIsFailing = rollupIsFailing
        self.id = id
        self.number = number
        self.title = title
        self.repository = repository
        self.branch = branch
        self.url = url
        self.isDraft = isDraft
        self.checks = checks
        self.rollupIsPending = rollupIsPending
    }

    /// "rocket"
    public var repositoryName: String {
        repository.split(separator: "/").last.map(String.init) ?? repository
    }

    /// The checks that count towards progress. A skipped check was never going to run.
    public var counted: [Check] { checks.filter { $0.state != .skipped } }
    public var finishedCount: Int { counted.count { $0.state.isFinished } }
    public var failedCount: Int { counted.count { $0.state == .failed } }
    public var skippedCount: Int { checks.count - counted.count }

    /// From 0 to 1. More checks can join while the first are running, so this can go back.
    public var progress: Double {
        counted.isEmpty ? 0 : Double(finishedCount) / Double(counted.count)
    }

    public var state: State {
        let counted = counted
        // One failure does not end the wait while the others are still going.
        if rollupIsPending || counted.contains(where: { !$0.state.isFinished }) { return .running }
        if rollupIsFailing || counted.contains(where: { $0.state == .failed }) { return .failed }
        return counted.isEmpty ? .none : .passed
    }

    /// The counted checks in the order a progress ring fills: finished ones as they
    /// finished, then those running, then those waiting.
    public var ring: [Check] {
        counted.enumerated()
            .sorted { Self.ringKey($0.element, $0.offset) < Self.ringKey($1.element, $1.offset) }
            .map(\.element)
    }

    private static func ringKey(_ check: Check, _ position: Int) -> (Int, Date, Int) {
        switch check.state {
        case .queued: (2, .distantPast, position)
        case .running: (1, .distantPast, position)
        default: (0, check.completedAt ?? .distantFuture, position)
        }
    }

    /// How long checks have been waiting or running on this commit, counting any moment
    /// once however many were going at it. Hours between a run and a later re-run of one
    /// job are not counted, so the figure never jumps when a job is run again.
    public func timeConsumed(at now: Date) -> TimeInterval {
        var total: TimeInterval = 0
        var open: ClosedRange<Date>?
        for span in checks.compactMap({ $0.span(until: now) }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let current = open, span.lowerBound <= current.upperBound {
                open = current.lowerBound...max(current.upperBound, span.upperBound)
            } else {
                total += open.map { $0.upperBound.timeIntervalSince($0.lowerBound) } ?? 0
                open = span
            }
        }
        return total + (open.map { $0.upperBound.timeIntervalSince($0.lowerBound) } ?? 0)
    }

    /// When the newest of its checks started.
    fileprivate var latestStart: Date {
        checks.compactMap(\.startedAt).max() ?? .distantPast
    }
}

extension Collection where Element == PullRequest {
    /// The ones to look at first: running (the newest run before the rest), then failed,
    /// then passed, then those with no checks; among those that stand the same, the
    /// user's own before other people's. Otherwise in the order given.
    public var byUrgency: [PullRequest] {
        func key(_ pullRequest: PullRequest, _ position: Int) -> (Int, Int, TimeInterval, Int) {
            let theirs = pullRequest.isMine ? 0 : 1
            return switch pullRequest.state {
            case .running: (0, theirs, -pullRequest.latestStart.timeIntervalSinceReferenceDate, position)
            case .failed: (1, theirs, 0, position)
            case .passed: (2, theirs, 0, position)
            case .none: (3, theirs, 0, position)
            }
        }
        return enumerated().sorted { key($0.element, $0.offset) < key($1.element, $1.offset) }.map(\.element)
    }

    /// Who opened these, each with how many they have open: the one with the most first,
    /// and by name among those with as many. Pull requests with no author are left out.
    public var authors: [(name: String, count: Int)] {
        Dictionary(grouping: self.filter { !$0.author.isEmpty }, by: \.author)
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }

    /// Only those the given people opened; everyone's if nobody is given.
    public func written(by authors: [String]) -> [PullRequest] {
        authors.isEmpty ? Array(self) : filter { authors.contains($0.author) }
    }

    /// The pull request to show: the one the user chose while it is still open, and
    /// otherwise the most urgent.
    public func shown(choosing id: PullRequest.ID?) -> PullRequest? {
        first { $0.id == id } ?? byUrgency.first
    }

    /// How long to wait before asking GitHub again, in seconds.
    public var pollInterval: TimeInterval {
        contains { $0.state == .running } ? 10 : 60
    }
}

public enum DurationFormat {
    /// "0:07", "2:41", and past the hour "1h 2m".
    public static func text(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        guard seconds >= 3600 else {
            return "\(seconds / 60):\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)"
        }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }
}
