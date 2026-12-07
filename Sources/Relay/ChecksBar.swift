import AppKit
import PRKit

/// What the checks bar says at one moment. Worked out from the model apart from the
/// drawing, so the bar is only redrawn when what it says has changed.
struct ChecksBarContent: Equatable {
    /// Ways of captioning it, longest first; a style uses the first that fits.
    var captions = ["Checks"]
    /// The time the checks have taken, or "–" when there is none to show.
    var figure = "–"
    /// How the pull request stands; nil when there is none to show.
    var state: PullRequest.State?
    /// One for each check, in the order they fill.
    var segments: [Check.State] = []
    var finished = 0
    /// A word about why there are no checks, when there are none.
    var note = ""
    /// An SF Symbol that goes with the note.
    var symbol = "arrow.triangle.pull"
    /// What is running breathes: bright on one second, dim on the next.
    var isLit = true
    /// The whole of it in words, for VoiceOver.
    var spoken = ""

    var progress: Double { segments.isEmpty ? 0 : Double(finished) / Double(segments.count) }
    var count: String { "\(finished)/\(segments.count)" }

    @MainActor
    init(model: ChecksModel) {
        if let pull = model.shown {
            self.init(pull, at: model.now)
        } else if !model.hasLoaded {
            self.init(note: "Asking GitHub…", symbol: "ellipsis")
        } else {
            switch model.problem {
            case .noCLI: self.init(note: "GitHub CLI needed", symbol: "terminal")
            case .signedOut: self.init(note: "Not signed in to GitHub", symbol: "person.crop.circle.badge.exclamationmark")
            case .failed: self.init(note: "Can’t reach GitHub", symbol: "wifi.slash")
            case nil: self.init(note: "No open pull requests", symbol: "arrow.triangle.pull")
            }
        }
    }

    init(note: String, symbol: String) {
        self.note = note
        self.symbol = symbol
        spoken = note
    }

    init(_ pull: PullRequest, at now: Date) {
        let name = "\(pull.repositoryName) #\(pull.number)"
        let time = DurationFormat.text(pull.timeConsumed(at: now))
        state = pull.state
        segments = pull.ring.map(\.state)
        finished = pull.finishedCount
        captions = [name, "#\(pull.number)"]
        switch pull.state {
        case .none:
            note = "No checks"
            symbol = "checklist.unchecked"
            spoken = "\(name), no checks"
        case .running where segments.isEmpty:
            // GitHub expects checks that have yet to appear.
            note = "Waiting for checks"
            symbol = "clock"
            spoken = "\(name), waiting for checks to start"
        case .running:
            figure = time
            isLit = Int(now.timeIntervalSinceReferenceDate) % 2 == 0
            spoken = "\(name), \(pull.finishedCount) of \(pull.counted.count) checks done, \(time)"
        case .passed:
            figure = time
            spoken = "\(name), all \(pull.counted.count) checks passed in \(time)"
        case .failed:
            figure = time
            spoken = "\(name), \(pull.failedCount) of \(pull.counted.count) checks failed"
        }
    }
}

/// The checks bar in the Dock, the twin of the memory bar, and every preview of it in the
/// gallery of styles. Drawn with Core Graphics for the same reason the memory bar is.
final class ChecksBarView: NSView {
    private(set) var style = ChecksStyles.fallback
    private var content: ChecksBarContent?
    /// True while the bar sits on glass that is not its own: the Dock's, or the gallery's.
    var isOnDock = false {
        didSet { if isOnDock != oldValue { needsDisplay = true } }
    }

    /// Takes the newest state, and redraws only if the bar would look any different.
    func show(_ content: ChecksBarContent, style: ChecksStyle) {
        guard content != self.content || style.id != self.style.id else { return }
        self.content = content
        self.style = style
        needsDisplay = true
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let content, let context = NSGraphicsContext.current?.cgContext else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        context.saveGState()
        style.draw(ChecksCanvas(context: context, rect: bounds, content: content, isDark: isDark, isOnDock: isOnDock))
        context.restoreGState()
    }

    // The layer keeps its last drawing until told otherwise.

    override func setFrameSize(_ newSize: NSSize) {
        let isChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if isChanged { needsDisplay = true }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityLabel() -> String? { "Pull request checks" }
    override func accessibilityValue() -> Any? { content?.spoken }
}
