import AppKit
import PRKit
import SwiftUI

/// The checks in full: a Liquid Glass panel that rises from the checks tile when it is
/// clicked, and goes away on a click anywhere else, as a menu would.
@MainActor
final class ChecksPanelController: NSObject, NSWindowDelegate {
    private static let cornerRadius: CGFloat = 26

    private let rising: RisingPanel
    private let model: ChecksModel

    init(model: ChecksModel) {
        self.model = model
        // The height is the content's own: it is told to the panel as soon as it is laid out,
        // and again whenever it changes.
        let size = CGSize(width: ChecksPanelView.width, height: 240)
        let panel = KeyPanel(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        rising = RisingPanel(panel: panel, size: size, takesKeyboard: true)
        super.init()

        let rising = rising
        let hosting = NSHostingView(
            rootView: ChecksPanelView(
                model: model, onClose: { [weak rising] in rising?.hide() },
                onHeight: { [weak rising] in rising?.resize(height: $0) }))
        hosting.sizingOptions = []

        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = Self.cornerRadius
        glass.contentView = hosting

        let root = NSView(frame: panel.contentLayoutRect)
        glass.frame = root.bounds
        glass.autoresizingMask = [.width, .height]
        root.addSubview(glass)
        panel.contentView = root
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide() }
    }

    /// `anchor` is the tile's frame on screen, when it is known.
    func toggle(above anchor: NSRect?) {
        // Whoever opens the panel wants to know how things stand now, not up to a minute ago.
        if !rising.isOpen { model.refresh() }
        rising.toggle(above: anchor)
    }

    func hide() {
        rising.hide()
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}

struct ChecksPanelView: View {
    @Bindable var model: ChecksModel
    /// Asks for the panel to be put away.
    var onClose: () -> Void = {}
    /// Told how tall the content is, so the panel can be exactly that tall.
    var onHeight: (CGFloat) -> Void = { _ in }

    static let width: CGFloat = 384
    /// A check's row, and how many show before the list scrolls.
    private static let rowHeight: CGFloat = 42
    private static let rowsShown: CGFloat = 6.5

    @Environment(\.colorScheme) private var colorScheme
    /// What the panel is showing: the checks, or one of the two things there are to choose.
    enum Mode { case checks, styles, repositories }
    @State var mode = Mode.checks
    /// The owner the list of repositories is narrowed to; nil shows every owner's.
    @State private var owner: String?

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch mode {
                case .styles: gallery
                case .repositories: repositories
                case .checks:
                    if let pull = model.shown {
                        details(of: pull)
                    } else {
                        nothing
                    }
                }
            }
            .frame(maxWidth: .infinity)
            Hairline().padding(.horizontal, 20)
            footer(model.shown)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
        // Pinned to the top while the panel catches up with a new height.
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Styles

    /// Every style, drawn as the bar in the Dock would be right now; click one to wear it.
    private var gallery: some View {
        // With nothing of the user's own to show, the styles are shown at work on a sample.
        let content =
            model.shown.flatMap { $0.counted.isEmpty ? nil : ChecksBarContent($0, at: model.now) }
            ?? ChecksBarContent(ChecksSamples.pullRequests(at: model.now)[0], at: model.now)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Style")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            // Three across: there are a dozen of them.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                ForEach(ChecksStyles.all) { style in
                    StyleTile(style: style, content: content, isChosen: style.id == model.styleID) {
                        model.styleID = style.id
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 16)
    }

    // MARK: A pull request

    private func details(of pull: PullRequest) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(pull)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 14)
            Hairline().padding(.horizontal, 20)
            if pull.checks.isEmpty {
                Blank(
                    symbol: "checklist.unchecked", title: "No Checks",
                    text: "Nothing has run on this pull request’s latest commit.")
            } else {
                let rows = VStack(spacing: 1) {
                    ForEach(Self.listed(pull.checks)) { check in
                        CheckRow(check: check, now: model.now, color: color(check.state)) {
                            open(check.url)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                if CGFloat(pull.checks.count) <= Self.rowsShown {
                    // A short list is simply as tall as its rows.
                    rows
                } else {
                    // A long one scrolls, and fades out at the foot to say there is more. No
                    // scroller is shown, so the times keep the right edge a short list has.
                    ScrollView { rows }
                        .scrollIndicators(.never)
                        .frame(height: Self.rowsShown * Self.rowHeight + 8)
                        .mask {
                            LinearGradient(
                                stops: [.init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                                startPoint: .top, endPoint: .bottom)
                        }
                }
            }
        }
    }

    private func header(_ pull: PullRequest) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(pull.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(
                        "\(pull.repository) #\(String(pull.number))\(pull.isDraft ? " · Draft" : "")"
                            + (pull.isMine || pull.author.isEmpty ? "" : " · \(pull.author)"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if model.pullRequests.count > 1 { switcher(showing: pull) }
            }

            HStack(alignment: .center, spacing: 14) {
                ProgressRing(states: pull.ring.map(\.state), color: color)
                    .frame(width: 52, height: 52)
                    .overlay { ringCentre(pull) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(pull.counted.isEmpty ? "–" : DurationFormat.text(pull.timeConsumed(at: model.now)))
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(Self.summary(of: pull))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func ringCentre(_ pull: PullRequest) -> some View {
        switch pull.state {
        case .passed:
            Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(color(.passed))
        case .failed:
            Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundStyle(color(.failed))
        case .running where pull.counted.isEmpty:
            Image(systemName: "clock").font(.system(size: 15, weight: .semibold)).foregroundStyle(.tertiary)
        case .running:
            Text("\(pull.finishedCount)/\(pull.counted.count)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        case .none:
            Image(systemName: "minus").font(.system(size: 15, weight: .semibold)).foregroundStyle(.tertiary)
        }
    }

    /// The button that changes which pull request is on show, here and on the Dock tile.
    private func switcher(showing pull: PullRequest) -> some View {
        Menu {
            Picker("Pull Request", selection: Binding(get: { pull.id }, set: { model.chosenID = $0 })) {
                ForEach(model.pullRequests) { other in
                    Label(
                        "\(other.repositoryName) #\(String(other.number)) · \(other.title)"
                            + (other.isMine || other.author.isEmpty ? "" : " (\(other.author))"),
                        systemImage: Self.symbol(for: other.state))
                        .tag(other.id)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if model.chosenID != nil {
                Divider()
                Button("Follow the Most Urgent") { model.chosenID = nil }
            }
        } label: {
            let position = (model.pullRequests.firstIndex { $0.id == pull.id } ?? 0) + 1
            HStack(spacing: 5) {
                Text("\(position) of \(model.pullRequests.count)").monospacedDigit()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(QuietButtonStyle())
        .fixedSize()
        .help("Show another pull request")
    }

    private func footer(_ pull: PullRequest?) -> some View {
        HStack(spacing: 8) {
            if mode == .checks {
                Button("Style", systemImage: "paintpalette") { show(.styles) }
                    .help("Choose how the bar in the Dock looks")
                Button("Repos", systemImage: "square.stack.3d.up") { show(.repositories) }
                    .help("Choose which repositories to watch")
            } else {
                Button("Done", systemImage: "checkmark") { show(.checks) }
            }
            Spacer(minLength: 4)
            if case .failed = model.problem {
                Label("Offline", systemImage: "wifi.slash")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .help("GitHub could not be reached; this is how things stood when it last could.")
            }
            if let pull, mode == .checks {
                Button("Open on GitHub", systemImage: "arrow.up.forward") { open(pull.url) }
                    .disabled(pull.url == nil)
                    .help(pull.branch.isEmpty ? "" : "Branch \(pull.branch)")
            }
        }
        .buttonStyle(QuietButtonStyle())
        .fixedSize(horizontal: false, vertical: true)
    }

    private func show(_ mode: Mode) {
        withAnimation(.snappy(duration: 0.2)) { self.mode = mode }
    }

    // MARK: Repositories

    /// As many repositories as one question to GitHub covers.
    private static let mostWatched = 12

    /// Which repositories to watch: an owner to narrow the list by, a tick for each one,
    /// and whose pull requests to show in them.
    private var repositories: some View {
        let all = model.repositories
        let owners = (all ?? []).reduce(into: [String]()) { found, name in
            if let owner = Self.owner(of: name), !found.contains(owner) { found.append(owner) }
        }
        let listed = (all ?? []).filter { owner == nil || Self.owner(of: $0) == owner }
        let isFull = model.watched.count >= Self.mostWatched
        let authors = model.fetched.authors
        let author = model.watchedAuthors.first
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Repositories")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                // Whose pull requests, among the people who have one open in what is watched.
                if !authors.isEmpty || author != nil {
                    HeaderMenu(
                        title: author ?? "Everyone",
                        selection: Binding(get: { author }, set: { model.watchedAuthors = $0.map { [$0] } ?? [] })
                    ) {
                        Text("Everyone").tag(String?.none)
                        ForEach(authors, id: \.name) { Text("\($0.name) (\($0.count))").tag(String?.some($0.name)) }
                        if let author, !authors.contains(where: { $0.name == author }) {
                            Text(author).tag(String?.some(author))
                        }
                    }
                    .help("Show one person’s pull requests")
                }
                if owners.count > 1 {
                    HeaderMenu(title: owner ?? "All Owners", selection: $owner) {
                        Text("All Owners").tag(String?.none)
                        ForEach(owners, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .help("Show one owner’s repositories")
                }
            }
            Text(
                model.watched.isEmpty
                    ? "None chosen, so Relay shows your own pull requests and the repositories you pushed to last."
                    : "Showing every open pull request in \(model.watched.count == 1 ? "the one chosen" : "the \(model.watched.count) chosen")."
                        + (isFull ? " That is as many as can be watched at once." : "")
            )
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if all == nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 30)
            } else if listed.isEmpty {
                Text("No repositories found.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(listed, id: \.self) { name in
                            let isWatched = model.watched.contains(name)
                            RepositoryRow(name: name, showsOwner: owner == nil, isWatched: isWatched) {
                                if isWatched {
                                    model.watched.removeAll { $0 == name }
                                } else if !isFull {
                                    model.watched.append(name)
                                }
                            }
                            .disabled(isFull && !isWatched)
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(height: min(CGFloat(listed.count), 7.5) * 31)
                .padding(.horizontal, -8)
            }

            if owner != nil || !model.watched.isEmpty {
                HStack(spacing: 8) {
                    if let owner {
                        let theirs = listed.filter { !model.watched.contains($0) }
                        Button("Watch All of \(owner)") {
                            model.watched += theirs.prefix(Self.mostWatched - model.watched.count)
                        }
                        .disabled(theirs.isEmpty || isFull)
                    }
                    if !model.watched.isEmpty {
                        Button("Clear") { model.watched = [] }
                            .help("Go back to your own pull requests and your recent repositories")
                    }
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .onAppear { model.loadRepositories() }
    }

    /// "acme" of "acme/rocket".
    private static func owner(of repository: String) -> String? {
        repository.split(separator: "/").first.map(String.init)
    }

    // MARK: Nothing to show

    @ViewBuilder
    private var nothing: some View {
        switch model.problem {
        case .noCLI:
            Blank(
                symbol: "terminal", title: "GitHub CLI Needed",
                text: "Relay reads your pull requests through gh, GitHub’s command-line tool, so it never holds a password or token itself."
            ) {
                Button("Get the GitHub CLI", systemImage: "arrow.up.forward") {
                    open(URL(string: "https://cli.github.com"))
                }
            }
        case .signedOut:
            Blank(
                symbol: "person.crop.circle.badge.exclamationmark", title: "Not Signed In",
                text: "Sign in to GitHub in Terminal, and your pull requests will appear here."
            ) {
                Button("Copy “gh auth login”", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("gh auth login", forType: .string)
                }
            }
        case .failed(let message):
            Blank(symbol: "wifi.slash", title: "Can’t Reach GitHub", text: message) {
                Button("Try Again", systemImage: "arrow.clockwise") { model.refresh() }
            }
        case nil where !model.hasLoaded:
            ProgressView().controlSize(.small).padding(.vertical, 40)
        case nil:
            Blank(
                symbol: "arrow.triangle.pull", title: "No Open Pull Requests",
                text: "When you open one, its checks show up here and in the Dock as they run.")
        }
    }

    // MARK: Words and colours

    private func color(_ state: Check.State) -> Color {
        Color(nsColor: ChecksStyles.color(for: state, isDark: colorScheme == .dark))
    }

    private func open(_ url: URL?) {
        guard let url else { return }
        NSWorkspace.shared.open(url)
        onClose()
    }

    /// What needs attention first: failures, then what is still going, then the rest.
    static func listed(_ checks: [Check]) -> [Check] {
        func rank(_ state: Check.State) -> Int {
            switch state {
            case .failed: 0
            case .running: 1
            case .queued: 2
            case .passed: 3
            case .skipped: 4
            }
        }
        return checks.enumerated().sorted { (rank($0.element.state), $0.offset) < (rank($1.element.state), $1.offset) }
            .map(\.element)
    }

    static func summary(of pull: PullRequest) -> String {
        let total = pull.counted.count
        let skipped = pull.skippedCount > 0 ? " · \(pull.skippedCount) skipped" : ""
        switch pull.state {
        case .none: return "No checks"
        case .running where total == 0: return "Waiting for checks to start"
        case .running:
            let failed = pull.failedCount > 0 ? " · \(pull.failedCount) failed" : ""
            return "\(pull.finishedCount) of \(total) checks done\(failed)"
        case .passed: return (total == 1 ? "1 check passed" : "All \(total) checks passed") + skipped
        case .failed: return "\(pull.failedCount) of \(total) checks failed" + skipped
        }
    }

    static func symbol(for state: PullRequest.State) -> String {
        switch state {
        case .none: "circle.dashed"
        case .running: "clock"
        case .passed: "checkmark.circle"
        case .failed: "xmark.circle"
        }
    }
}

/// The checks bar as a widget on the screen: what the Dock shows, and with it what the
/// Dock has no room for - what the pull request is called, and its checks by name, the
/// ones that need attention first.
struct ChecksWidgetView: View {
    let model: ChecksModel
    /// A style to wear in place of the one chosen for the Dock; for pictures.
    var wearing: ChecksStyle?
    private var style: ChecksStyle { wearing ?? model.style }
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let content = ChecksBarContent(model: model)
        // The style chosen for the Dock covers the whole widget: its bar across the top, and
        // its ground on down beneath, with the rest written on that ground.
        ZStack {
            BarPreview(style: style, content: content, isWidget: true)
            WidgetSquare {
                VStack(alignment: .leading, spacing: 0) {
                    if let pull = model.shown {
                        details(of: pull)
                    } else {
                        Spacer(minLength: 0)
                        Image(systemName: content.symbol)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 13)
                .padding(.top, WidgetSquare<EmptyView>.side * (WidgetBar.aspect + WidgetBar.drop) + 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            // Light lettering on a dark ground and dark on a light one, whatever the Mac is set to.
            .environment(\.colorScheme, style.groundIsDark.map { $0 ? .dark : .light } ?? colorScheme)
        }
        .accessibilityElement(children: .combine)
    }

    private func color(_ state: Check.State) -> Color {
        // By the ground the widget is written on, which need not be the Mac's own appearance.
        Color(nsColor: ChecksStyles.color(for: state, isDark: style.groundIsDark ?? (colorScheme == .dark)))
    }

    private func details(of pull: PullRequest) -> some View {
        // As many checks as there is room for; the rest are counted.
        let listed = ChecksPanelView.listed(pull.counted)
        let shown = listed.prefix(listed.count > 3 ? 2 : 3)
        // The face above already has the time and how far along it is; here is the rest.
        return VStack(alignment: .leading, spacing: 0) {
            Text(pull.title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text(Self.summary(of: pull).prefix(1).uppercased() + Self.summary(of: pull).dropFirst())
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 1)

            Spacer(minLength: 6)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(shown) { check in
                    HStack(spacing: 5) {
                        Circle().fill(color(check.state)).frame(width: 6, height: 6)
                        Text(check.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(check.duration(at: model.now).map(DurationFormat.text) ?? "")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                if listed.count > shown.count {
                    Text("and \(listed.count - shown.count) more").foregroundStyle(.tertiary)
                }
            }
            .font(.system(size: 10.5))
        }
    }

    /// The panel's summary in as few words as fit on a line with the repository.
    private static func summary(of pull: PullRequest) -> String {
        let total = pull.counted.count
        switch pull.state {
        case .none: return "no checks"
        case .running: return total == 0 ? "waiting" : "\(pull.finishedCount) of \(total) done"
        case .passed: return total == 1 ? "1 passed" : "all \(total) passed"
        case .failed: return "\(pull.failedCount) of \(total) failed"
        }
    }
}

/// A quiet capsule, the same in light and dark and on any glass: the one kind of button
/// Relay's panels have.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.primary.opacity(configuration.isPressed ? 0.18 : 0.09), in: .capsule)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.capsule)
    }
}

/// A quiet capsule at the head of the list that names what is chosen and opens a menu of
/// what else could be.
private struct HeaderMenu<Choices: View>: View {
    let title: String
    @Binding var selection: String?
    @ViewBuilder var choices: Choices

    var body: some View {
        Menu {
            Picker(title, selection: $selection) { choices }
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(QuietButtonStyle())
        .fixedSize()
    }
}

/// One repository to watch or not: its name, its owner where owners are mixed, and a tick.
private struct RepositoryRow: View {
    let name: String
    let showsOwner: Bool
    let isWatched: Bool
    let toggle: () -> Void

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let halves = name.split(separator: "/", maxSplits: 1)
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: isWatched ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(isWatched ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                Text(halves.last.map(String.init) ?? name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if showsOwner, halves.count == 2 {
                    Text(halves[0]).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(.primary.opacity(isHovered && isEnabled ? 0.08 : 0), in: .rect(cornerRadius: 8))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(name)
        .accessibilityAddTraits(isWatched ? .isSelected : [])
    }
}

/// What the panel says when it has nothing to list: a symbol, a line, a sentence, and
/// at most one thing to do about it. Sized to its words, not to the panel.
private struct Blank<Action: View>: View {
    let symbol: String
    let title: String
    let text: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 5)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            action
                .buttonStyle(QuietButtonStyle())
                .padding(.top, 8)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension Blank where Action == EmptyView {
    init(symbol: String, title: String, text: String) {
        self.init(symbol: symbol, title: title, text: text) { EmptyView() }
    }
}

/// One style in the gallery: the bar itself at Dock proportions, and its name beneath.
private struct StyleTile: View {
    let style: ChecksStyle
    let content: ChecksBarContent
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 5) {
                BarPreview(style: style, content: content)
                    .aspectRatio(176.0 / 48, contentMode: .fit)
                    // The clear styles need something to be clear over.
                    .background(.primary.opacity(style.isClear ? 0.07 : 0), in: .rect(cornerRadius: 10))
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .opacity(isChosen ? 1 : 0)
                    }
                VStack(alignment: .leading, spacing: 0) {
                    Text(style.name).font(.system(size: 12, weight: .medium))
                    Text(style.style).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .padding(.leading, 4)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(style.name), \(style.style)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The Dock's own bar view, so a preview cannot differ from the real thing.
private struct BarPreview: NSViewRepresentable {
    let style: ChecksStyle
    let content: ChecksBarContent
    /// On a widget the bar heads a square, and its style covers the whole of it.
    var isWidget = false

    func makeNSView(context: Context) -> ChecksBarView {
        let view = ChecksBarView(frame: .zero)
        view.isOnDock = true
        return view
    }

    func updateNSView(_ view: ChecksBarView, context: Context) {
        view.isWidget = isWidget
        view.show(content, style: style)
    }
}

/// One check: how it stands, what it is, and how long it took. Clicking it opens its page.
private struct CheckRow: View {
    let check: Check
    let now: Date
    let color: Color
    let open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(check.state == .queued || check.state == .skipped ? AnyShapeStyle(.tertiary) : AnyShapeStyle(color))
                    .symbolEffect(.pulse, isActive: check.state == .running)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 0) {
                    Text(check.name)
                        .font(.system(size: 13))
                        .foregroundStyle(check.state == .skipped ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !check.workflow.isEmpty {
                        Text(check.workflow)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(trailing)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            // One height whether or not the check has a workflow to name beneath it.
            .frame(height: 41)
            .background(.primary.opacity(isHovered && check.url != nil ? 0.08 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(check.url == nil)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(check.name), \(word), \(trailing)")
    }

    private var symbol: String {
        switch check.state {
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .running: "circle.dotted.circle"
        case .queued: "clock"
        case .skipped: "slash.circle"
        }
    }

    private var word: String {
        switch check.state {
        case .passed: "passed"
        case .failed: "failed"
        case .running: "running"
        case .queued: "waiting"
        case .skipped: "skipped"
        }
    }

    private var trailing: String {
        switch check.state {
        case .skipped: "Skipped"
        case .queued: "Waiting"
        default: check.duration(at: now).map(DurationFormat.text) ?? ""
        }
    }
}

/// The checks as a ring, one arc each, filling clockwise from twelve.
private struct ProgressRing: View {
    let states: [Check.State]
    let color: (Check.State) -> Color
    /// How thick the ring is drawn.
    var width: CGFloat = 5.5

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2 - width / 2
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            func arc(from start: Double, to end: Double) -> Path {
                Path { path in
                    path.addArc(
                        center: centre, radius: radius, startAngle: .degrees(start * 360 - 90),
                        endAngle: .degrees(end * 360 - 90), clockwise: false)
                }
            }
            guard !states.isEmpty else {
                context.stroke(arc(from: 0, to: 1), with: .color(color(.queued)), lineWidth: width)
                return
            }
            let count = Double(states.count)
            // Rounded ends reach half a line's width past the arc, so the gap allows for them;
            // with too many checks to keep apart, they run together.
            let separate = states.count > 1 && states.count <= 24
            let gap = separate ? Double(width + 2.5) / Double(2 * .pi * radius) : 0
            for (index, state) in states.enumerated() {
                let start = Double(index) / count + gap / 2
                let end = Double(index + 1) / count - gap / 2
                context.stroke(
                    arc(from: start, to: max(start + 0.001, end)), with: .color(color(state)),
                    style: StrokeStyle(lineWidth: width, lineCap: separate ? .round : .butt))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct Hairline: View {
    var body: some View {
        Rectangle().fill(.primary.opacity(0.1)).frame(height: 1)
    }
}
