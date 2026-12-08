import AppKit
import Observation
import PRKit

/// Why there are no checks to show.
enum ChecksProblem: Error, Equatable, Sendable {
    /// The GitHub CLI is not installed anywhere Relay looks.
    case noCLI
    /// It is installed, but nobody is signed in to it.
    case signedOut
    /// Anything else, in GitHub's or the CLI's own words: no network, a refused token.
    case failed(String)
}

/// Asks GitHub through the `gh` command-line tool, which already holds the user's sign-in,
/// so Relay never sees or stores a token.
enum GitHubCLI {
    /// Where `gh` is. An app opened from the Finder is not given the shell's PATH, so the
    /// usual places are tried first.
    static func locate() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let usual = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "\(home)/.local/bin", "\(home)/bin"]
        let path = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        return (usual + path).lazy.map { URL(fileURLWithPath: $0).appendingPathComponent("gh") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// The open pull requests, in the repositories the user chose to watch if any were
    /// chosen, or why they could not be had.
    static func pullRequests(watching repositories: [String] = []) -> Result<[PullRequest], ChecksProblem> {
        ask(GitHub.query(watching: repositories), read: GitHub.pullRequests)
    }

    /// The repositories there are to choose from.
    static func repositories() -> Result<[String], ChecksProblem> {
        ask(GitHub.repositoriesQuery, read: GitHub.repositories)
    }

    /// Puts a question to GitHub and reads the answer, or says why it could not be had.
    /// Blocks while `gh` runs (about a second), so it is called away from the main thread.
    private static func ask<Answer>(
        _ query: String, timeout: TimeInterval = 20, read: (Data) throws -> Answer
    ) -> Result<Answer, ChecksProblem> {
        guard let tool = locate() else { return .failure(.noCLI) }
        let process = Process()
        process.executableURL = tool
        process.arguments = ["api", "graphql", "-f", "query=\(query)"]
        var environment = ProcessInfo.processInfo.environment
        environment["GH_PROMPT_DISABLED"] = "1"
        environment["NO_COLOR"] = "1"
        process.environment = environment
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return .failure(.failed(error.localizedDescription)) }

        // A `gh` that hangs (a stalled connection) must not stop the checks for good.
        // Asked to stop first, and made to if it has not gone two seconds later.
        let watchdog = DispatchWorkItem {
            guard process.isRunning else { return }
            process.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        // Both pipes are read to the end before waiting: a long answer fills a pipe, and
        // `gh` would then wait for a reader that is waiting for `gh`.
        nonisolated(unsafe) var complaint = Data()
        let reading = DispatchGroup()
        DispatchQueue.global().async(group: reading) {
            complaint = errors.fileHandleForReading.readDataToEndOfFile()
        }
        let answer = output.fileHandleForReading.readDataToEndOfFile()
        reading.wait()
        process.waitUntilExit()
        watchdog.cancel()

        do {
            // GitHub can refuse part of the question and answer the rest; `gh` then exits
            // with an error, but what it printed is still good.
            return .success(try read(answer))
        } catch {
            let said = String(decoding: complaint, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if process.terminationStatus == 4 || said.contains("gh auth login") { return .failure(.signedOut) }
            if process.terminationReason == .uncaughtSignal {
                return .failure(.failed("GitHub took too long to answer."))
            }
            let read = (error as? GitHub.Failure)?.message ?? "GitHub could not be reached."
            return .failure(.failed(said.isEmpty ? read : said))
        }
    }
}

/// The user's open pull requests and their checks, kept up to date while Relay runs.
@MainActor
@Observable
final class ChecksModel {
    private static let defaultsKey = "checks.chosen"

    /// The pull requests on show, most urgent first: those of the chosen authors, among
    /// all that GitHub sent.
    private(set) var pullRequests: [PullRequest] = []
    /// Every pull request GitHub sent, whoever opened it.
    private(set) var fetched: [PullRequest] = []
    /// Set while the last attempt to ask GitHub failed.
    private(set) var problem: ChecksProblem?
    /// False until GitHub has answered, or failed to, for the first time.
    private(set) var hasLoaded = false
    /// The current time, moved on every second while checks are running so that the time
    /// they have taken counts up.
    private(set) var now = Date()

    /// The pull request the user picked in the panel; nil follows the most urgent.
    var chosenID: PullRequest.ID? {
        didSet {
            guard chosenID != oldValue else { return }
            defaults?.set(chosenID, forKey: Self.defaultsKey)
            onChange?()
        }
    }

    /// Which of the styles the bar is drawn in.
    var styleID: String {
        didSet {
            guard styleID != oldValue else { return }
            defaults?.set(styleID, forKey: Self.styleKey)
            onChange?()
        }
    }

    var style: ChecksStyle { ChecksStyles.style(id: styleID) }

    /// The repositories the user chose to watch, "acme/rocket". Empty watches the user's
    /// own pull requests and the repositories they pushed to most recently.
    var watched: [String] {
        didSet {
            guard watched != oldValue else { return }
            defaults?.set(watched, forKey: Self.watchedKey)
            // What is on show belongs to the old choice, and so do the people chosen in it.
            hasLoaded = false
            fetched = []
            pullRequests = []
            watchedAuthors = []
            onChange?()
            refresh()
        }
    }

    /// Whose pull requests to show, by GitHub name, among those in the repositories being
    /// watched. Empty shows everyone's.
    var watchedAuthors: [String] {
        didSet {
            guard watchedAuthors != oldValue else { return }
            defaults?.set(watchedAuthors, forKey: Self.authorsKey)
            show()
            onChange?()
        }
    }

    /// Puts on show the chosen authors' share of what GitHub sent.
    private func show() {
        pullRequests = fetched.written(by: watchedAuthors).byUrgency
        // A choice only lasts as long as its pull request is on show.
        if let chosenID, problem == nil, hasLoaded, !pullRequests.contains(where: { $0.id == chosenID }) {
            self.chosenID = nil
        }
        updateTicker()
    }

    private static let authorsKey = "checks.authors"

    /// The repositories there are to choose from; nil until they have been asked for.
    private(set) var repositories: [String]?

    /// Asks GitHub which repositories there are, the first time the list is wanted.
    func loadRepositories() {
        guard repositories == nil, !isSample, !isListing else { return }
        isListing = true
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) { GitHubCLI.repositories() }.value
            guard let self else { return }
            self.isListing = false
            // Whatever was chosen stays on the list, whether or not GitHub still offers it.
            self.repositories = ((try? result.get()) ?? []) + self.watched.filter { !((try? result.get()) ?? []).contains($0) }
        }
    }

    @ObservationIgnored private var isListing = false
    private static let watchedKey = "checks.repositories"

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let defaults: UserDefaults?

    /// The pull request the tile and the panel are showing.
    var shown: PullRequest? { pullRequests.shown(choosing: chosenID) }

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        chosenID = defaults?.string(forKey: Self.defaultsKey)
        styleID = defaults?.string(forKey: Self.styleKey) ?? ChecksStyles.fallback.id
        watched = defaults?.stringArray(forKey: Self.watchedKey) ?? []
        watchedAuthors = defaults?.stringArray(forKey: Self.authorsKey) ?? []
    }

    /// A model that shows the given pull requests and never asks GitHub: for pictures, and
    /// for `--demo-checks`. Nothing chosen in it is saved.
    init(
        sample: [PullRequest], problem: ChecksProblem? = nil, now: Date = Date(), chosenID: PullRequest.ID? = nil,
        styleID: String = ChecksStyles.fallback.id
    ) {
        defaults = nil
        isSample = true
        watched = []
        // For pictures: the repositories the sample pull requests are in, and a few more.
        repositories = ["acme/rocket", "acme/docs", "acme/launchpad", "umar/relay", "umar/dotfiles"]
        fetched = sample
        pullRequests = sample.byUrgency
        watchedAuthors = []
        self.problem = problem
        self.now = now
        self.chosenID = chosenID
        self.styleID = styleID
        hasLoaded = true
    }

    @ObservationIgnored private var isSample = false
    /// True while `gh` is out asking.
    @ObservationIgnored private var isAsking = false
    private static let styleKey = "checks.style"

    func start() {
        // Sample pull requests only need their seconds counted.
        guard !isSample else { return updateTicker() }
        guard polling == nil else { return }
        refresh()
        // Whatever was running when the Mac went to sleep has moved on.
        observers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } })
    }

    /// Asks GitHub now, and from then on as often as the checks call for. One question is
    /// out at a time: starting again drops the wait, not a question already asked.
    func refresh() {
        // A question already on its way will do; only a wait is worth cutting short.
        guard !isSample, !isAsking else { return }
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let asked = self?.watched else { return }
                self?.isAsking = true
                let result = await Task.detached(priority: .utility) {
                    GitHubCLI.pullRequests(watching: asked)
                }.value
                guard let self else { return }
                self.isAsking = false
                // The choice of repositories changed while GitHub was answering: ask again.
                guard asked == self.watched else { continue }
                self.take(result)
                try? await Task.sleep(for: .seconds(self.pullRequests.pollInterval))
            }
        }
    }

    private func take(_ result: Result<[PullRequest], ChecksProblem>) {
        hasLoaded = true
        now = Date()
        switch result {
        case .success(let fresh):
            fetched = fresh
            problem = nil
        case .failure(let reason):
            problem = reason
            // A dropped connection keeps what was last known; without `gh` or a sign-in
            // there is nothing to keep.
            if reason == .noCLI || reason == .signedOut { fetched = [] }
        }
        show()
        onChange?()
    }

    /// Runs the seconds only while something on show is counting.
    private func updateTicker() {
        let isCounting = pullRequests.contains { $0.state == .running }
        if isCounting, ticker == nil {
            // On the second, as the clock ticks, so the figure never repeats or skips one.
            let nextSecond = Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down) + 1.01)
            let timer = Timer(fire: nextSecond, interval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.now = Date()
                    self?.onChange?()
                }
            }
            timer.tolerance = 0.02
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        } else if !isCounting, let timer = ticker {
            timer.invalidate()
            ticker = nil
        }
    }
}

/// Invented pull requests, for pictures and for trying the bar without waiting for a real
/// one: one with checks running, one that failed, one that passed.
enum ChecksSamples {
    static func pullRequests(at now: Date = Date()) -> [PullRequest] {
        func ago(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(-seconds) }
        func check(_ name: String, _ workflow: String, _ state: Check.State, _ start: TimeInterval?, _ end: TimeInterval? = nil) -> Check {
            Check(
                id: "\(workflow)/\(name)", name: name, workflow: workflow, state: state, startedAt: start.map(ago),
                completedAt: end.map(ago), url: URL(string: "https://github.com"))
        }
        let running = PullRequest(
            id: "sample-1", number: 42, title: "Add the launch checklist", repository: "acme/rocket",
            branch: "launch-checklist", url: URL(string: "https://github.com"),
            checks: [
                check("lint", "CI", .passed, 161, 139), check("build (macOS)", "CI", .passed, 161, 84),
                check("build (Linux)", "CI", .passed, 160, 71), check("unit tests", "CI", .passed, 160, 48),
                check("typecheck", "CI", .passed, 159, 118), check("docs", "Pages", .passed, 158, 122),
                check("security scan", "CodeQL", .passed, 158, 20), check("integration tests", "CI", .running, 84),
                check("end-to-end", "CI", .running, 71), check("preview/deploy", "", .running, 48),
                check("bundle size", "CI", .queued, nil), check("release notes", "Release", .queued, nil),
                check("delete branch", "Housekeeping", .skipped, 160, 160),
            ], rollupIsPending: true)
        let failed = PullRequest(
            id: "sample-2", number: 39, title: "Retry telemetry uploads when the link drops", repository: "acme/rocket",
            branch: "telemetry-retry", url: URL(string: "https://github.com"),
            checks: [
                check("lint", "CI", .passed, 1900, 1880), check("build (macOS)", "CI", .passed, 1900, 1790),
                check("unit tests", "CI", .failed, 1900, 1722), check("typecheck", "CI", .passed, 1899, 1850),
                check("integration tests", "CI", .failed, 1790, 1548), check("docs", "Pages", .passed, 1898, 1860),
            ])
        let passed = PullRequest(
            id: "sample-3", number: 7, title: "Tidy the README", repository: "acme/docs", branch: "tidy",
            url: URL(string: "https://github.com"), isDraft: true,
            checks: [
                check("spelling", "Docs", .passed, 5400, 5362), check("links", "Docs", .passed, 5400, 5341),
                check("build site", "Pages", .passed, 5399, 5328),
            ])
        // Two people's work, so there is someone to choose between.
        return zip([running, failed, passed], ["mira", "sam", "mira"]).map { pull, author in
            var pull = pull
            pull.author = author
            return pull
        }
    }
}

/// `--checks-status` prints what the Dock tile would show; for checking the GitHub sign-in.
enum ChecksStatus {
    static func printNow() -> Bool {
        // The same repositories the app itself is set to watch.
        switch GitHubCLI.pullRequests(watching: UserDefaults.standard.stringArray(forKey: "checks.repositories") ?? []) {
        case .success(let pullRequests):
            print(pullRequests.isEmpty ? "No open pull requests." : "\(pullRequests.count) open:")
            let now = Date()
            for pull in pullRequests.byUrgency {
                print(
                    "  \(pull.repository) #\(pull.number)  \(pull.state)  \(pull.finishedCount)/\(pull.counted.count)"
                        + "  \(DurationFormat.text(pull.timeConsumed(at: now)))  \(pull.title)")
            }
            return true
        case .failure(.noCLI):
            print("The GitHub CLI (gh) was not found. Install it from https://cli.github.com")
        case .failure(.signedOut):
            print("Not signed in to GitHub. Run: gh auth login")
        case .failure(.failed(let message)):
            print(message)
        }
        return false
    }
}
