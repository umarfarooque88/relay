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
    /// Whether the gallery of styles is showing in place of the checks.
    @State var showsStyles = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if showsStyles {
                    gallery
                } else if let pull = model.shown {
                    details(of: pull)
                } else {
                    nothing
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
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 14) {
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
                    Text("\(pull.repository) #\(String(pull.number))\(pull.isDraft ? " · Draft" : "")")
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
                    Label("\(other.repositoryName) #\(String(other.number)) · \(other.title)", systemImage: Self.symbol(for: other.state))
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
            Button(showsStyles ? "Done" : "Style", systemImage: showsStyles ? "checkmark" : "paintpalette") {
                withAnimation(.snappy(duration: 0.2)) { showsStyles.toggle() }
            }
            .buttonStyle(QuietButtonStyle())
            .fixedSize()
            .help("Choose how the bar in the Dock looks")
            if let branch = pull?.branch, !branch.isEmpty, !showsStyles {
                Label(branch, systemImage: "arrow.triangle.branch")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                    .help(branch)
            }
            Spacer(minLength: 4)
            if case .failed = model.problem {
                Label("Offline", systemImage: "wifi.slash")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .help("GitHub could not be reached; this is how things stood when it last could.")
            }
            if let pull {
                Button("Open on GitHub", systemImage: "arrow.up.forward") { open(pull.url) }
                    .buttonStyle(QuietButtonStyle())
                    .fixedSize()
                    .disabled(pull.url == nil)
            }
        }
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

    func makeNSView(context: Context) -> ChecksBarView {
        let view = ChecksBarView(frame: .zero)
        view.isOnDock = true
        return view
    }

    func updateNSView(_ view: ChecksBarView, context: Context) {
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

    var body: some View {
        Canvas { context, size in
            let width: CGFloat = 5.5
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
