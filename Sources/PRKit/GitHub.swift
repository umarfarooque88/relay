import Foundation

/// The one question Relay asks GitHub, and how its answer is read.
public enum GitHub {
    public struct Failure: Error, Equatable, Sendable {
        public var message: String

        public init(_ message: String) {
            self.message = message
        }
    }

    /// The open pull requests the signed-in user would want to see, with every check on
    /// each one's newest commit: their own wherever they are, and everyone's in the
    /// repositories they pushed to most recently. Asked through `viewer` rather than
    /// search, which can take a while to notice a pull request that was only just opened.
    /// Costs 2 of GitHub's 5,000 points an hour each time it is asked.
    // ponytail: the user's 30 most recently changed pull requests, 15 in each of the 8
    // repositories last pushed to, and the first 100 checks on each; page through them
    // if someone really has more.
    public static let query = """
        query {
          viewer {
            login
            pullRequests(states: OPEN, first: 30, orderBy: {field: UPDATED_AT, direction: DESC}) {
              nodes { ...pull }
            }
            repositories(
              first: 8, orderBy: {field: PUSHED_AT, direction: DESC},
              affiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER],
              ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER]
            ) {
              nodes {
                pullRequests(states: OPEN, first: 15, orderBy: {field: UPDATED_AT, direction: DESC}) {
                  nodes { ...pull }
                }
              }
            }
          }
        }

        """ + pullFragment

    /// The question when the user has chosen which repositories to watch: every open pull
    /// request in each of those, asked for by name, and nothing else. With none chosen, or
    /// none that are names of repositories, it is the usual question.
    // ponytail: the first 12 chosen repositories; raise it if someone watches more.
    public static func query(watching names: [String]) -> String {
        let chosen = names.compactMap(repository).prefix(12)
        guard !chosen.isEmpty else { return query }
        let asked = chosen.enumerated().map { index, repository in
            """
              r\(index): repository(owner: "\(repository.owner)", name: "\(repository.name)") {
                pullRequests(states: OPEN, first: 30, orderBy: {field: UPDATED_AT, direction: DESC}) {
                  nodes { ...pull }
                }
              }
            """
        }
        return "query {\n  viewer { login }\n\(asked.joined(separator: "\n"))\n}\n\n" + pullFragment
    }

    /// "acme/rocket" as its two halves, if that is what it is. A chosen name is written
    /// into the question, so anything that is not plainly a name is refused.
    private static func repository(_ name: String) -> (owner: String, name: String)? {
        let halves = name.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard halves.count == 2,
            halves.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) })
        else { return nil }
        return (String(halves[0]), String(halves[1]))
    }

    /// The repositories the user can choose from, most recently pushed to first.
    public static let repositoriesQuery = """
        query {
          viewer {
            repositories(
              first: 100, orderBy: {field: PUSHED_AT, direction: DESC},
              affiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER],
              ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER]
            ) { nodes { nameWithOwner } }
          }
        }
        """

    /// Reads GitHub's answer to `repositoriesQuery`: their names, "acme/rocket".
    public static func repositories(from data: Data) throws -> [String] {
        struct Listing: Decodable {
            struct Payload: Decodable { let viewer: Viewer? }
            struct Viewer: Decodable { let repositories: Nodes<Named>? }
            struct Named: Decodable { let nameWithOwner: String }
            let errors: [Answer.Problem]?
            let data: Payload?
        }
        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else {
            throw Failure("GitHub's answer could not be read.")
        }
        guard let nodes = listing.data?.viewer?.repositories?.nodes else {
            throw Failure(listing.errors?.first?.message ?? "GitHub sent no repositories.")
        }
        return nodes.compactMap { $0?.nameWithOwner }
    }

    private static let pullFragment = """
        fragment pull on PullRequest {
          id number title url isDraft headRefName
          author { login }
          repository { nameWithOwner }
          commits(last: 1) { nodes { commit { statusCheckRollup {
            state
            contexts(first: 100) { nodes {
              __typename
              ... on CheckRun {
                id name status conclusion startedAt completedAt detailsUrl
                checkSuite { workflowRun { workflow { name } } }
              }
              ... on StatusContext { id context state createdAt targetUrl }
            } }
          } } } }
        }
        """

    /// Reads GitHub's answer to `query`: the user's own first, then the rest in the order
    /// their repositories were given, each pull request once.
    public static func pullRequests(from data: Data) throws -> [PullRequest] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let answer = try? decoder.decode(Answer.self, from: data) else {
            throw Failure("GitHub's answer could not be read.")
        }
        // An answer can carry both: errors for what the token may not see, and the rest.
        guard let payload = answer.data, let viewer = payload.viewer,
            viewer.pullRequests != nil || viewer.repositories != nil || payload.askedByName
        else {
            throw Failure(answer.errors?.first?.message ?? "GitHub sent no pull requests.")
        }
        let own = viewer.pullRequests?.nodes ?? []
        // Either the repositories last pushed to, or the ones the user chose by name.
        let shared = ((viewer.repositories?.nodes ?? []) + payload.chosen).flatMap { $0?.pullRequests?.nodes ?? [] }
        var seen = Set<String>()
        // What is listed as the user's own is theirs even if GitHub left the author out.
        let all =
            own.compactMap { $0 }.map { ($0, true) }
            + shared.compactMap { $0 }.map { ($0, viewer.login != nil && $0.author?.login == viewer.login) }
        return all.filter { seen.insert($0.0.id).inserted }
            .map { node, isMine in
                var pullRequest = node.pullRequest
                pullRequest.isMine = isMine
                return pullRequest
            }
    }

    /// A link is only kept if it leads to a web page: these are opened when clicked, and a
    /// check's link is chosen by whoever posted the check.
    private static func webPage(_ address: String?) -> URL? {
        guard let address, let url = URL(string: address), let scheme = url.scheme?.lowercased(),
            scheme == "https" || scheme == "http", url.host() != nil
        else { return nil }
        return url
    }

    // MARK: The shape of the answer

    private struct Answer: Decodable {
        struct Problem: Decodable { let message: String }
        /// `viewer`, and beside it the repositories asked for by name as r0, r1, and so on.
        struct Payload: Decodable {
            struct Key: CodingKey {
                var stringValue: String
                var intValue: Int? { nil }
                init(stringValue: String) { self.stringValue = stringValue }
                init?(intValue: Int) { nil }
                /// 3 for "r3".
                var position: Int? { stringValue.hasPrefix("r") ? Int(stringValue.dropFirst()) : nil }
            }

            let viewer: Viewer?
            /// In the order they were asked for; nil for one GitHub would not show.
            let chosen: [Repository?]
            let askedByName: Bool

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: Key.self)
                viewer = try? container.decodeIfPresent(Viewer.self, forKey: Key(stringValue: "viewer"))
                let keys = container.allKeys.filter { $0.position != nil }.sorted { $0.position! < $1.position! }
                chosen = keys.map { try? container.decodeIfPresent(Repository.self, forKey: $0) }
                askedByName = !keys.isEmpty
            }
        }
        struct Repository: Decodable { let pullRequests: Nodes<Node>? }
        struct Viewer: Decodable {
            let login: String?
            let pullRequests: Nodes<Node>?
            let repositories: Nodes<Repository>?
        }

        let errors: [Problem]?
        let data: Payload?
    }

    /// A list in which an element that cannot be read is passed over, not allowed to
    /// spoil the rest: one odd pull request should not hide the others.
    private struct Nodes<Element: Decodable>: Decodable {
        /// Reads as any value at all, which is how an element is stepped over.
        private struct Anything: Decodable {
            init(from decoder: Decoder) {}
        }
        private enum Key: CodingKey { case nodes }

        var nodes: [Element?]?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            guard container.contains(.nodes), try !container.decodeNil(forKey: .nodes) else { return }
            var list = try container.nestedUnkeyedContainer(forKey: .nodes)
            var nodes: [Element?] = []
            while !list.isAtEnd {
                if try list.decodeNil() {
                    nodes.append(nil)
                } else if let element = try? list.decode(Element.self) {
                    nodes.append(element)
                } else {
                    // A failed read leaves the list where it was; step over the element.
                    _ = try list.decode(Anything.self)
                }
            }
            self.nodes = nodes
        }
    }

    private struct Node: Decodable {
        struct Repository: Decodable { let nameWithOwner: String }
        struct Head: Decodable { let commit: Commit? }
        struct Commit: Decodable { let statusCheckRollup: Rollup? }
        struct Rollup: Decodable {
            let state: String?
            let contexts: Nodes<Context>?
        }

        let id: String
        let number: Int
        let title: String
        let url: String?
        let isDraft: Bool?
        let headRefName: String?
        let repository: Repository?
        let author: Author?
        let commits: Nodes<Head>?

        struct Author: Decodable { let login: String? }

        var pullRequest: PullRequest {
            let rollup = commits?.nodes?.last??.commit?.statusCheckRollup
            var pullRequest = base(rollup)
            pullRequest.author = author?.login ?? ""
            return pullRequest
        }

        private func base(_ rollup: Rollup?) -> PullRequest {
            PullRequest(
                id: id, number: number, title: title, repository: repository?.nameWithOwner ?? "",
                branch: headRefName ?? "", url: webPage(url), isDraft: isDraft ?? false,
                checks: rollup?.contexts?.nodes?.compactMap { $0?.check } ?? [],
                rollupIsPending: rollup?.state == "PENDING" || rollup?.state == "EXPECTED",
                rollupIsFailing: rollup?.state == "FAILURE" || rollup?.state == "ERROR")
        }
    }

    /// A check run or a commit status; which fields are present says which.
    private struct Context: Decodable {
        struct Suite: Decodable { let workflowRun: Run? }
        struct Run: Decodable { let workflow: Workflow? }
        struct Workflow: Decodable { let name: String? }

        let id: String?
        // A check run:
        let name: String?
        let status: String?
        let conclusion: String?
        let startedAt: Date?
        let completedAt: Date?
        let detailsUrl: String?
        let checkSuite: Suite?
        // A commit status:
        let context: String?
        let state: String?
        let createdAt: Date?
        let targetUrl: String?

        var check: Check? {
            if let name, let status {
                return Check(
                    id: id ?? name, name: name, workflow: checkSuite?.workflowRun?.workflow?.name ?? "",
                    state: Check.State(status: status, conclusion: conclusion), startedAt: startedAt,
                    completedAt: completedAt, url: webPage(detailsUrl))
            }
            if let context, let state {
                let state = Check.State(commitStatus: state)
                // A status only says when it was posted: the start of the wait for a
                // pending one, and the end of it for a finished one.
                return Check(
                    id: id ?? context, name: context, workflow: "", state: state, startedAt: createdAt,
                    completedAt: state.isFinished ? createdAt : nil, url: webPage(targetUrl))
            }
            return nil
        }
    }
}
