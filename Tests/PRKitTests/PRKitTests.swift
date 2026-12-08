import Foundation
import Testing

@testable import PRKit

/// A moment on 2026-12-07, UTC.
private func at(_ time: String) -> Date {
    try! Date("2026-12-07T\(time)Z", strategy: .iso8601)
}

private func check(
    _ name: String, _ state: Check.State, from start: String? = nil, to end: String? = nil
) -> Check {
    Check(id: name, name: name, workflow: "CI", state: state, startedAt: start.map(at), completedAt: end.map(at))
}

private func pullRequest(
    _ number: Int, _ checks: [Check], rollupIsPending: Bool = false
) -> PullRequest {
    PullRequest(
        id: "PR\(number)", number: number, title: "Change \(number)", repository: "acme/rocket",
        branch: "change-\(number)", checks: checks, rollupIsPending: rollupIsPending)
}

// MARK: Reading GitHub's answer

/// What `gh api graphql` prints for the query, with invented names.
private let answer = Data(
    #"""
    {"data": {"viewer": {"pullRequests": {"nodes": [
      {
        "id": "PR_one", "number": 42, "title": "Add the launch checklist", "isDraft": false,
        "url": "https://github.com/acme/rocket/pull/42", "headRefName": "launch-checklist",
        "repository": {"nameWithOwner": "acme/rocket"},
        "commits": {"nodes": [{"commit": {"statusCheckRollup": {"state": "PENDING", "contexts": {"nodes": [
          {"__typename": "CheckRun", "id": "CR_1", "name": "build", "status": "COMPLETED", "conclusion": "SUCCESS",
           "startedAt": "2026-12-07T07:48:30Z", "completedAt": "2026-12-07T07:50:00Z",
           "detailsUrl": "https://github.com/acme/rocket/actions/runs/1/job/1",
           "checkSuite": {"workflowRun": {"workflow": {"name": "CI"}}}},
          {"__typename": "CheckRun", "id": "CR_2", "name": "test", "status": "IN_PROGRESS", "conclusion": null,
           "startedAt": "2026-12-07T07:48:31Z", "completedAt": null,
           "detailsUrl": "https://github.com/acme/rocket/actions/runs/1/job/2",
           "checkSuite": {"workflowRun": {"workflow": {"name": "CI"}}}},
          {"__typename": "CheckRun", "id": "CR_3", "name": "lint", "status": "QUEUED", "conclusion": null,
           "startedAt": null, "completedAt": null, "detailsUrl": null, "checkSuite": {"workflowRun": null}},
          {"__typename": "StatusContext", "id": "SC_1", "context": "preview/deploy", "state": "SUCCESS",
           "createdAt": "2026-12-07T07:49:00Z", "targetUrl": "https://preview.example.com/42"}
        ]}}}}]}
      },
      null,
      {
        "id": "PR_two", "number": 7, "title": "Tidy the README", "isDraft": true,
        "url": "https://github.com/acme/docs/pull/7", "headRefName": "tidy",
        "repository": {"nameWithOwner": "acme/docs"},
        "commits": {"nodes": [{"commit": {"statusCheckRollup": null}}]}
      }
    ]}}}}
    """#.utf8)

@Test func readsPullRequestsAndTheirChecks() throws {
    let pullRequests = try GitHub.pullRequests(from: answer)
    // The null is a pull request the token may not see; it is passed over.
    #expect(pullRequests.map(\.number) == [42, 7])

    let first = try #require(pullRequests.first)
    #expect(first.id == "PR_one")
    #expect(first.title == "Add the launch checklist")
    #expect(first.repository == "acme/rocket")
    #expect(first.repositoryName == "rocket")
    #expect(first.branch == "launch-checklist")
    #expect(first.url == URL(string: "https://github.com/acme/rocket/pull/42"))
    #expect(!first.isDraft)
    #expect(first.rollupIsPending)
    #expect(first.checks.map(\.name) == ["build", "test", "lint", "preview/deploy"])
    #expect(first.checks.map(\.state) == [.passed, .running, .queued, .passed])

    let build = first.checks[0]
    #expect(build.id == "CR_1")
    #expect(build.workflow == "CI")
    #expect(build.startedAt == at("07:48:30"))
    #expect(build.completedAt == at("07:50:00"))
    #expect(build.url == URL(string: "https://github.com/acme/rocket/actions/runs/1/job/1"))

    // A check that is not from Actions has no workflow, and a queued one no times.
    #expect(first.checks[2].workflow == "")
    #expect(first.checks[2].startedAt == nil)

    // A commit status only says when it was posted, which for a finished one is when it finished.
    let status = first.checks[3]
    #expect(status.startedAt == at("07:49:00"))
    #expect(status.completedAt == at("07:49:00"))
    #expect(status.url == URL(string: "https://preview.example.com/42"))

    let second = pullRequests[1]
    #expect(second.isDraft)
    #expect(second.checks.isEmpty)
    #expect(!second.rollupIsPending)
}

@Test func saysWhatGitHubSaidWhenItRefuses() {
    let refusal = Data(#"{"errors": [{"message": "Bad credentials"}]}"#.utf8)
    #expect(throws: GitHub.Failure("Bad credentials")) { try GitHub.pullRequests(from: refusal) }
    #expect(throws: GitHub.Failure.self) { try GitHub.pullRequests(from: Data("not json".utf8)) }
}

@Test func keepsWhatItCouldReadWhenGitHubAlsoComplains() throws {
    // An organisation that wants single sign-on hides its pull requests and says so,
    // alongside the ones that could be read.
    let partial = Data(
        #"""
        {"errors": [{"message": "Resource protected by organization SAML enforcement."}],
         "data": {"viewer": {"pullRequests": {"nodes": [null, {
            "id": "PR_x", "number": 3, "title": "Fix", "isDraft": false, "url": "https://github.com/a/b/pull/3",
            "headRefName": "fix", "repository": {"nameWithOwner": "a/b"}, "commits": {"nodes": []}}]}}}}
        """#.utf8)
    #expect(try GitHub.pullRequests(from: partial).map(\.number) == [3])
}

@Test func readsEveryOpenPullRequestInTheUsersRepositories() throws {
    func node(_ number: Int, by author: String) -> String {
        """
        {"id": "PR_\(number)", "number": \(number), "title": "Change \(number)", "isDraft": false,
         "url": "https://github.com/acme/rocket/pull/\(number)", "headRefName": "b\(number)",
         "author": {"login": "\(author)"}, "repository": {"nameWithOwner": "acme/rocket"},
         "commits": {"nodes": []}}
        """
    }
    // Number 1 is the user's own, so it is listed twice: once as theirs, once in its repository.
    let answer = Data(
        """
        {"data": {"viewer": {"login": "umar",
          "pullRequests": {"nodes": [\(node(1, by: "umar"))]},
          "repositories": {"nodes": [
            {"pullRequests": {"nodes": [\(node(2, by: "sam")), \(node(1, by: "umar"))]}},
            null,
            {"pullRequests": {"nodes": [\(node(3, by: "umar"))]}}]}}}}
        """.utf8)
    let pullRequests = try GitHub.pullRequests(from: answer)
    #expect(pullRequests.map(\.number) == [1, 2, 3])
    #expect(pullRequests.map(\.isMine) == [true, false, true])
    #expect(pullRequests.map(\.author) == ["umar", "sam", "umar"])
}

@Test func asksOnlyAboutTheChosenRepositories() {
    let query = GitHub.query(watching: ["acme/rocket", "acme/docs.site"])
    #expect(query.contains(#"r0: repository(owner: "acme", name: "rocket")"#))
    #expect(query.contains(#"r1: repository(owner: "acme", name: "docs.site")"#))
    #expect(query.contains("login"))
    // The recent repositories are not asked about once some have been chosen.
    #expect(!query.contains("PUSHED_AT"))
    // With none chosen it is the usual question.
    #expect(GitHub.query(watching: []) == GitHub.query)
}

@Test func leavesOutNamesThatAreNotRepositories() {
    // A saved name is written into the question, so it must be a name and nothing more.
    #expect(GitHub.query(watching: [#"a/b") { viewer { id } } #"#, "no-slash", "a/b/c", ""]) == GitHub.query)
    let query = GitHub.query(watching: [#"x/y" }"#, "acme/rocket"])
    #expect(query.contains(#"r0: repository(owner: "acme", name: "rocket")"#))
    #expect(!query.contains("x/y"))
}

@Test func readsTheChosenRepositoriesPullRequests() throws {
    let answer = Data(
        """
        {"data": {"viewer": {"login": "umar"},
          "r0": {"pullRequests": {"nodes": [{
            "id": "PR_1", "number": 1, "title": "One", "isDraft": false, "url": null, "headRefName": "one",
            "author": {"login": "sam"}, "repository": {"nameWithOwner": "acme/rocket"}, "commits": {"nodes": []}}]}},
          "r1": null,
          "r2": {"pullRequests": {"nodes": [{
            "id": "PR_2", "number": 2, "title": "Two", "isDraft": false, "url": null, "headRefName": "two",
            "author": {"login": "umar"}, "repository": {"nameWithOwner": "acme/docs"}, "commits": {"nodes": []}}]}}}}
        """.utf8)
    let pullRequests = try GitHub.pullRequests(from: answer)
    #expect(pullRequests.map(\.number) == [1, 2])
    #expect(pullRequests.map(\.isMine) == [false, true])
    #expect(pullRequests.map(\.repository) == ["acme/rocket", "acme/docs"])
}

@Test func listsTheRepositoriesToChooseFrom() throws {
    let answer = Data(
        """
        {"data": {"viewer": {"repositories": {"nodes": [
          {"nameWithOwner": "acme/rocket"}, null, {"nameWithOwner": "umar/relay"}, {"nameWithOwner": "acme/docs"}]}}}}
        """.utf8)
    #expect(try GitHub.repositories(from: answer) == ["acme/rocket", "umar/relay", "acme/docs"])
    #expect(throws: GitHub.Failure("Bad credentials")) {
        try GitHub.repositories(from: Data(#"{"errors": [{"message": "Bad credentials"}]}"#.utf8))
    }
}

@Test func showsOnlyTheChosenAuthorsPullRequests() {
    func by(_ author: String, _ number: Int) -> PullRequest {
        var pull = pullRequest(number, [])
        pull.author = author
        return pull
    }
    let all = [by("sam", 1), by("umar", 2), by("sam", 3), by("", 4), by("ada", 5)]
    // Who there is to choose from, with how many each has open, the busiest first.
    #expect(all.authors.map(\.name) == ["sam", "ada", "umar"])
    #expect(all.authors.map(\.count) == [2, 1, 1])
    #expect(all.written(by: ["sam"]).map(\.number) == [1, 3])
    #expect(all.written(by: ["umar", "ada"]).map(\.number) == [2, 5])
    // Nobody chosen is everybody.
    #expect(all.written(by: []).map(\.number) == [1, 2, 3, 4, 5])
    // Someone chosen who has nothing open leaves nothing to show.
    #expect(all.written(by: ["zed"]).isEmpty)
}

@Test func putsTheUsersOwnBeforeOthersThatStandTheSame() {
    var theirs = pullRequest(1, [check("a", .failed)])
    theirs.isMine = false
    let mine = pullRequest(2, [check("a", .failed)])
    var theirsRunning = pullRequest(3, [check("a", .running)])
    theirsRunning.isMine = false
    // Something running still comes first, whoever's it is.
    #expect([theirs, mine, theirsRunning].byUrgency.map(\.number) == [3, 2, 1])
}

@Test func passesOverAPullRequestItCannotRead() throws {
    // The second has no number; the first and the third are still worth showing.
    func node(_ number: String) -> String {
        """
        {"id": "PR_\(number)", "number": \(number), "title": "Fix", "isDraft": false, "url": null,
         "headRefName": "fix", "repository": {"nameWithOwner": "a/b"},
         "commits": {"nodes": [{"commit": null}]}}
        """
    }
    let answer = Data(
        #"{"data": {"viewer": {"pullRequests": {"nodes": [\#(node("1")), \#(node("null")), \#(node("3"))]}}}}"#.utf8)
    #expect(try GitHub.pullRequests(from: answer).map(\.number) == [1, 3])
}

@Test func believesGitHubWhenItSaysSomethingFailed() throws {
    // Only the first hundred checks are asked for; GitHub's own summary covers them all.
    func state(rollup: String) throws -> PullRequest.State? {
        let answer = Data(
            """
            {"data": {"viewer": {"pullRequests": {"nodes": [{
              "id": "PR_x", "number": 3, "title": "Fix", "isDraft": false, "url": "https://github.com/a/b/pull/3",
              "headRefName": "fix", "repository": {"nameWithOwner": "a/b"},
              "commits": {"nodes": [{"commit": {"statusCheckRollup": {"state": "\(rollup)", "contexts": {"nodes": [
                {"__typename": "StatusContext", "id": "SC", "context": "ci", "state": "SUCCESS",
                 "createdAt": "2026-12-07T07:49:00Z", "targetUrl": null}]}}}}]}}]}}}}
            """.utf8)
        return try GitHub.pullRequests(from: answer).first?.state
    }
    #expect(try state(rollup: "SUCCESS") == .passed)
    #expect(try state(rollup: "FAILURE") == .failed)
    #expect(try state(rollup: "ERROR") == .failed)
}

@Test func onlyKeepsLinksToWebPages() throws {
    // Any app can post a check with a link of its choosing, and Relay opens links when clicked.
    func link(_ address: String) throws -> URL? {
        let answer = Data(
            """
            {"data": {"viewer": {"pullRequests": {"nodes": [{
              "id": "PR_x", "number": 3, "title": "Fix", "isDraft": false, "url": "https://github.com/a/b/pull/3",
              "headRefName": "fix", "repository": {"nameWithOwner": "a/b"},
              "commits": {"nodes": [{"commit": {"statusCheckRollup": {"state": "SUCCESS", "contexts": {"nodes": [
                {"__typename": "StatusContext", "id": "SC", "context": "ci", "state": "SUCCESS",
                 "createdAt": "2026-12-07T07:49:00Z", "targetUrl": "\(address)"}]}}}}]}}]}}}}
            """.utf8)
        return try GitHub.pullRequests(from: answer).first?.checks.first?.url
    }
    #expect(try link("https://ci.example.com/1") == URL(string: "https://ci.example.com/1"))
    #expect(try link("file:///Applications/Calculator.app") == nil)
    #expect(try link("x-apple.systempreferences:com.apple.preference.security") == nil)
    #expect(try link("") == nil)
}

@Test func sortsGitHubsStatesIntoFive() {
    #expect(Check.State(status: "QUEUED", conclusion: nil) == .queued)
    #expect(Check.State(status: "WAITING", conclusion: nil) == .queued)
    #expect(Check.State(status: "PENDING", conclusion: nil) == .queued)
    #expect(Check.State(status: "REQUESTED", conclusion: nil) == .queued)
    #expect(Check.State(status: "IN_PROGRESS", conclusion: nil) == .running)
    #expect(Check.State(status: "COMPLETED", conclusion: "SUCCESS") == .passed)
    // GitHub counts a neutral check as passing.
    #expect(Check.State(status: "COMPLETED", conclusion: "NEUTRAL") == .passed)
    #expect(Check.State(status: "COMPLETED", conclusion: "SKIPPED") == .skipped)
    for conclusion in ["FAILURE", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE", "STALE"] {
        #expect(Check.State(status: "COMPLETED", conclusion: conclusion) == .failed)
    }

    // Commit statuses have one word for it. A pending one is being worked on elsewhere.
    #expect(Check.State(commitStatus: "SUCCESS") == .passed)
    #expect(Check.State(commitStatus: "PENDING") == .running)
    #expect(Check.State(commitStatus: "EXPECTED") == .queued)
    #expect(Check.State(commitStatus: "FAILURE") == .failed)
    #expect(Check.State(commitStatus: "ERROR") == .failed)
}

// MARK: Progress

@Test func leavesSkippedChecksOutOfTheCount() {
    let pull = pullRequest(1, [
        check("build", .passed), check("test", .running), check("lint", .failed),
        check("deploy", .queued), check("delete-branch", .skipped), check("notify", .skipped),
    ])
    #expect(pull.counted.map(\.name) == ["build", "test", "lint", "deploy"])
    #expect(pull.finishedCount == 2)
    #expect(pull.failedCount == 1)
    #expect(pull.skippedCount == 2)
    #expect(pull.progress == 0.5)
}

@Test func hasNoProgressWithNothingToCount() {
    #expect(pullRequest(1, []).progress == 0)
    #expect(pullRequest(1, [check("notify", .skipped)]).progress == 0)
}

@Test func isRunningWhileAnyCheckIs() {
    #expect(pullRequest(1, []).state == .none)
    #expect(pullRequest(1, [check("a", .passed), check("b", .skipped)]).state == .passed)
    #expect(pullRequest(1, [check("a", .passed), check("b", .failed)]).state == .failed)
    #expect(pullRequest(1, [check("a", .passed), check("b", .running)]).state == .running)
    #expect(pullRequest(1, [check("a", .passed), check("b", .queued)]).state == .running)
    // One has already failed, but the rest are still going: there is more to wait for.
    #expect(pullRequest(1, [check("a", .failed), check("b", .running)]).state == .running)
    // Every check so far is done, but GitHub is still expecting one that has yet to appear.
    #expect(pullRequest(1, [check("a", .passed)], rollupIsPending: true).state == .running)
    // Checks that were all skipped decided nothing.
    #expect(pullRequest(1, [check("a", .skipped)]).state == .none)
}

@Test func fillsTheRingInTheOrderChecksFinish() {
    let pull = pullRequest(1, [
        check("queued", .queued),
        check("slow", .passed, from: "07:48:00", to: "07:55:00"),
        check("running", .running, from: "07:48:00"),
        check("skipped", .skipped),
        check("quick", .failed, from: "07:48:00", to: "07:49:00"),
    ])
    #expect(pull.ring.map(\.name) == ["quick", "slow", "running", "queued"])
}

// MARK: Time

@Test func countsTheTimeChecksWereActive() {
    // Three checks side by side: the time is from the first start to the last finish.
    let together = pullRequest(1, [
        check("a", .passed, from: "07:48:00", to: "07:50:00"),
        check("b", .passed, from: "07:48:10", to: "07:53:00"),
        check("c", .failed, from: "07:49:00", to: "07:49:30"),
    ])
    #expect(together.timeConsumed(at: at("09:00:00")) == 300)
}

@Test func keepsCountingWhileAChecksRuns() {
    let pull = pullRequest(1, [
        check("a", .passed, from: "07:48:00", to: "07:50:00"),
        check("b", .running, from: "07:48:10"),
    ])
    #expect(pull.timeConsumed(at: at("07:51:00")) == 180)
    #expect(pull.timeConsumed(at: at("07:52:00")) == 240)
}

@Test func doesNotCountTheHoursBeforeAReRun() {
    // The first run took five minutes; one job was run again three hours later.
    let pull = pullRequest(1, [
        check("a", .passed, from: "07:48:00", to: "07:53:00"),
        check("b", .running, from: "10:48:00"),
    ])
    #expect(pull.timeConsumed(at: at("10:48:40")) == 340)
}

@Test func givesNoTimeToChecksThatNeverRan() {
    let pull = pullRequest(1, [
        check("a", .passed, from: "07:48:00", to: "07:49:00"),
        // GitHub stamps a skipped check as finishing a second before it started.
        check("skipped", .skipped, from: "08:49:48", to: "08:49:47"),
        check("queued", .queued),
    ])
    #expect(pull.timeConsumed(at: at("09:00:00")) == 60)
    #expect(pullRequest(2, []).timeConsumed(at: at("09:00:00")) == 0)
}

@Test func timesEachCheck() {
    #expect(check("a", .passed, from: "07:48:00", to: "07:50:05").duration(at: at("09:00:00")) == 125)
    #expect(check("a", .running, from: "07:48:00").duration(at: at("07:48:20")) == 20)
    #expect(check("a", .queued).duration(at: at("09:00:00")) == nil)
    #expect(check("a", .skipped, from: "08:49:48", to: "08:49:47").duration(at: at("09:00:00")) == nil)
    // A clock that is a little behind GitHub's must not print a negative time.
    #expect(check("a", .running, from: "07:48:00").duration(at: at("07:47:58")) == 0)
}

@Test func printsTimesTheWayAStopwatchDoes() {
    #expect(DurationFormat.text(0) == "0:00")
    #expect(DurationFormat.text(7.9) == "0:07")
    #expect(DurationFormat.text(161) == "2:41")
    #expect(DurationFormat.text(3599) == "59:59")
    #expect(DurationFormat.text(3600) == "1h 0m")
    #expect(DurationFormat.text(3725) == "1h 2m")
    #expect(DurationFormat.text(-5) == "0:00")
}

// MARK: Several pull requests

@Test func putsTheMostUrgentFirst() {
    let idle = pullRequest(1, [])
    let passed = pullRequest(2, [check("a", .passed)])
    let failed = pullRequest(3, [check("a", .failed)])
    let running = pullRequest(4, [check("a", .running, from: "07:48:00")])
    let newerRun = pullRequest(5, [check("a", .running, from: "07:52:00")])
    #expect([idle, passed, failed, running, newerRun].byUrgency.map(\.number) == [5, 4, 3, 2, 1])
}

@Test func showsTheChosenPullRequestUntilItGoes() {
    let running = pullRequest(4, [check("a", .running)])
    let passed = pullRequest(2, [check("a", .passed)])
    #expect([passed, running].shown(choosing: nil)?.number == 4)
    #expect([passed, running].shown(choosing: "PR2")?.number == 2)
    // The chosen one was merged; fall back to whichever matters most.
    #expect([running].shown(choosing: "PR2")?.number == 4)
    #expect([PullRequest]().shown(choosing: "PR2") == nil)
}

@Test func asksMoreOftenWhileChecksRun() {
    #expect([pullRequest(1, [check("a", .running)])].pollInterval == 10)
    #expect([pullRequest(1, [check("a", .passed)])].pollInterval == 60)
    #expect([PullRequest]().pollInterval == 60)
}
