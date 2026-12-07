import Foundation

/// The one question Relay asks GitHub, and how its answer is read.
public enum GitHub {
    public struct Failure: Error, Equatable, Sendable {
        public var message: String

        public init(_ message: String) {
            self.message = message
        }
    }

    /// The signed-in user's open pull requests with every check on each one's newest
    /// commit, most recently changed first. Asked through `viewer` rather than search,
    /// which can take a while to notice a pull request that was only just opened.
    // ponytail: the 50 most recently changed pull requests and the first 100 checks on
    // each; page through both if someone really has more.
    public static let query = """
        query {
          viewer {
            pullRequests(states: OPEN, first: 50, orderBy: {field: UPDATED_AT, direction: DESC}) {
              nodes {
                id number title url isDraft headRefName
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
            }
          }
        }
        """

    /// Reads GitHub's answer to `query`.
    public static func pullRequests(from data: Data) throws -> [PullRequest] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let answer = try? decoder.decode(Answer.self, from: data) else {
            throw Failure("GitHub's answer could not be read.")
        }
        // An answer can carry both: errors for what the token may not see, and the rest.
        guard let nodes = answer.data?.viewer?.pullRequests.nodes else {
            throw Failure(answer.errors?.first?.message ?? "GitHub sent no pull requests.")
        }
        return nodes.compactMap { $0?.pullRequest }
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
        struct Payload: Decodable { let viewer: Viewer? }
        struct Viewer: Decodable { let pullRequests: Nodes<Node> }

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
        let commits: Nodes<Head>?

        var pullRequest: PullRequest {
            let rollup = commits?.nodes?.last??.commit?.statusCheckRollup
            return PullRequest(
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
