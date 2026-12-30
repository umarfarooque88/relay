import AppKit

/// Relay has no Dock tile of its own. It keeps a Liquid Glass memory bar and a clock laid
/// over a slot of blank spacers in the Dock; clicking the bar opens the full readout above
/// it, and clicking the clock opens its faces and time zones.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = MemoryModel()
    private let clock = ClockModel()
    /// `--demo-checks` shows invented pull requests in place of the user's own, to try the
    /// bar and its styles without waiting for a real check to run.
    private let checks =
        CommandLine.arguments.contains("--demo-checks")
        ? ChecksModel(sample: ChecksSamples.pullRequests()) : ChecksModel()
    private let watchdog = WatchdogModel()
    private let locator = DockLocator()
    private var detailPanel: DetailPanelController?
    private var clockPanel: ClockPanelController?
    private var checksPanel: ChecksPanelController?
    private var watchdogPanel: WatchdogPanelController?
    private var bar: BarOverlayController?
    private var trackingTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        clock.start()
        checks.start()
        detailPanel = DetailPanelController(model: model)
        clockPanel = ClockPanelController(model: clock)
        checksPanel = ChecksPanelController(model: checks)
        watchdogPanel = WatchdogPanelController(model: watchdog)

        let bar = BarOverlayController(model: model, clock: clock, checks: checks, watchdog: watchdog)
        bar.onClick = { [weak self] in self?.toggleDetails() }
        bar.onCPUClick = { [weak self] in self?.showDetails(above: self?.bar?.cpuFrame) }
        bar.onClockClick = { [weak self] in self?.toggleClockSettings() }
        bar.onChecksClick = { [weak self] in self?.toggleChecks() }
        bar.onWatchdogClick = { [weak self] in self?.toggleWatchdog() }
        bar.menuProvider = { [weak self] in self?.makeMenu() }
        // The first click of a double-click opens the piece's panel; it has no business
        // staying open over a piece that has just moved.
        bar.onWidgetChange = { [weak self] in
            self?.detailPanel?.hide()
            self?.clockPanel?.hide()
            self?.checksPanel?.hide()
            self?.watchdogPanel?.hide()
        }
        self.bar = bar
        // `Relay --toggle-widget <piece>` asks the Relay that is running to do this.
        DistributedNotificationCenter.default().addObserver(
            forName: WidgetCommand.name, object: nil, queue: .main
        ) { [weak self] note in
            let piece = note.object as? String ?? ""
            MainActor.assumeIsolated { self?.bar?.toggleWidget(named: piece) }
        }

        // The Dock re-centres whenever an app opens or quits; follow it closely.
        placeBar()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeBar() }
        }
        RunLoop.main.add(timer, forMode: .common)
        trackingTimer = timer

        // After the first pass of the run loop, so the bar is already on screen behind it.
        DispatchQueue.main.async { Setup.runIfNeeded() }
    }

    /// Opening the app again while it is running toggles the full readout.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        toggleDetails()
        return false
    }

    private func placeBar() {
        bar?.place(in: DockLocator.isTrusted ? locator.locate() : .missing)
    }

    // MARK: Actions

    // The panels open over the same stretch of screen, so only one is open at a time.

    @objc private func toggleDetails() {
        showDetails(above: bar?.barFrame)
    }

    /// The readout covers memory and the processor both, and opens over whichever was clicked.
    private func showDetails(above frame: NSRect?) {
        clockPanel?.hide()
        checksPanel?.hide()
        watchdogPanel?.hide()
        detailPanel?.toggle(above: frame)
    }

    @objc private func toggleClockSettings() {
        detailPanel?.hide()
        checksPanel?.hide()
        watchdogPanel?.hide()
        clockPanel?.toggle(above: bar?.clockFrame ?? bar?.barFrame)
    }

    @objc private func toggleChecks() {
        detailPanel?.hide()
        clockPanel?.hide()
        watchdogPanel?.hide()
        checksPanel?.toggle(above: bar?.checksFrame ?? bar?.barFrame)
    }

    @objc private func toggleWatchdog() {
        detailPanel?.hide()
        clockPanel?.hide()
        checksPanel?.hide()
        watchdogPanel?.toggle(above: bar?.watchdogFrame ?? bar?.barFrame)
    }

    /// Straight from the menu; with no combo yet, the panel opens to say so.
    @objc private func armWatchdog() {
        watchdog.arm()
        if watchdog.problem != nil { toggleWatchdog() }
    }

    // Moving Relay means reordering the Dock's settings and restarting the Dock, the only
    // way it will read them again, so it is something asked for by name and never the
    // result of a drag. Dragging the icons either side of Relay moves it with no restart.

    @objc private func moveLeft() { move(by: -1) }
    @objc private func moveRight() { move(by: 1) }

    /// Moves the slot past the one Dock item on that side of it.
    private func move(by direction: CGFloat) {
        guard DockLocator.isTrusted, let slot = bar?.slotFrame, let tile = bar?.clockFrame?.width ?? bar?.barFrame?.height
        else { return }
        // A point a tile and a bit beyond the slot's edge is nearest the gap on the far
        // side of its neighbour.
        _ = locator.moveSlot(nearX: direction < 0 ? slot.minX - tile * 1.3 : slot.maxX + tile * 1.3)
    }

    @objc private func openActivityMonitor() {
        ActivityMonitor.open()
    }

    @objc private func allowAccessibility() {
        Setup.openAccessibilitySettings()
    }

    @objc private func addSlotToDock() {
        DockSlot.install()
    }

    @objc private func fillSlot() {
        DockSlot.fill()
    }

    @objc private func toggleOpenAtLogin() {
        LoginItem.set(!LoginItem.isOn)
    }

    @objc private func removeFromDock() {
        switch Setup.confirmRemoval() {
        case .cancel: return
        case .quit: return NSApp.terminate(nil)
        case .remove: break
        }
        LoginItem.set(false)
        DockSlot.remove()
        NSApp.terminate(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Show or Hide Details", action: #selector(toggleDetails), keyEquivalent: "")
        menu.addItem(withTitle: "Open Activity Monitor", action: #selector(openActivityMonitor), keyEquivalent: "")
        menu.addItem(
            withTitle: "Clock Face and Time Zone…", action: #selector(toggleClockSettings), keyEquivalent: "")
        menu.addItem(withTitle: "Pull Request Checks…", action: #selector(toggleChecks), keyEquivalent: "")
        menu.addItem(withTitle: "Watchdog…", action: #selector(toggleWatchdog), keyEquivalent: "")
        menu.addItem(withTitle: "Arm Watchdog", action: #selector(armWatchdog), keyEquivalent: "")

        // Setup steps appear only while they are still needed.
        let needsAccess = !DockLocator.isTrusted
        let needsSlot = !DockSlot.isInstalled
        let needsSpaces = DockSlot.missingSpaces > 0
        if needsAccess || needsSlot || needsSpaces {
            menu.addItem(.separator())
            if needsSlot {
                menu.addItem(withTitle: "Add Slot to Dock", action: #selector(addSlotToDock), keyEquivalent: "")
            }
            if needsSpaces {
                menu.addItem(
                    withTitle: "Add \(Setup.missingPieces) to Dock", action: #selector(fillSlot), keyEquivalent: "")
            }
            if needsAccess {
                menu.addItem(
                    withTitle: "Allow Accessibility Access…", action: #selector(allowAccessibility),
                    keyEquivalent: "")
            }
        }

        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleOpenAtLogin), keyEquivalent: "")
        login.state = LoginItem.isOn ? .on : .off
        if bar?.slotFrame != nil, DockLocator.isTrusted {
            let move = NSMenuItem(title: "Move in Dock", action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            submenu.addItem(withTitle: "Move Left", action: #selector(moveLeft), keyEquivalent: "")
            submenu.addItem(withTitle: "Move Right", action: #selector(moveRight), keyEquivalent: "")
            submenu.addItem(.separator())
            let note = submenu.addItem(withTitle: "Restarts the Dock once", action: nil, keyEquivalent: "")
            note.isEnabled = false
            for item in submenu.items where item.action != nil { item.target = self }
            move.submenu = submenu
            menu.addItem(move)
        }
        if !needsSlot {
            menu.addItem(withTitle: "Remove from Dock and Quit…", action: #selector(removeFromDock), keyEquivalent: "")
        }
        menu.addItem(withTitle: "Quit Relay", action: #selector(quit), keyEquivalent: "")
        for item in menu.items where !item.isSeparatorItem { item.target = self }
        return menu
    }
}

let arguments = CommandLine.arguments
if let flag = arguments.firstIndex(of: "--render-icon"), arguments.indices.contains(flag + 1) {
    exit(AppIcon.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--render-preview <png>` draws the bar and the readout with the current readings and a
// sample history into an image, for checking the layout without the screen.
if let flag = arguments.firstIndex(of: "--render-preview"), arguments.indices.contains(flag + 1) {
    exit(Preview.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--render-faces <png>` draws every clock face into one image; see FaceSheet for its options.
if let flag = arguments.firstIndex(of: "--render-faces"), arguments.indices.contains(flag + 1) {
    exit(FaceSheet.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--render-clock-panel <png>` draws the clock's panel of faces and time zones.
if let flag = arguments.firstIndex(of: "--render-clock-panel"), arguments.indices.contains(flag + 1) {
    exit(ClockPanelPreview.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--move-slot <x>` does what dropping the bar at screen position x does; for scripting and tests.
if let flag = arguments.firstIndex(of: "--move-slot"), arguments.indices.contains(flag + 1),
    let x = Double(arguments[flag + 1])
{
    exit(DockLocator().moveSlot(nearX: x) ? 0 : 1)
}

// `--open-at-login on|off|status` changes or reports whether Relay opens at login.
if let flag = arguments.firstIndex(of: "--open-at-login"), arguments.indices.contains(flag + 1) {
    switch arguments[flag + 1] {
    case "on": exit(LoginItem.set(true) ? 0 : 1)
    case "off": exit(LoginItem.set(false) ? 0 : 1)
    default:
        print(LoginItem.isOn ? "on" : "off")
        exit(0)
    }
}

/// What `--toggle-widget` sends to the Relay that is already running.
enum WidgetCommand {
    static let name = Notification.Name("local.relay.toggle-widget")
}

// `--toggle-widget bar|cpu|clock|checks` does what a double-click on that piece does, in the
// Relay that is running: out of the Dock as a widget, or back into it.
if let flag = arguments.firstIndex(of: "--toggle-widget"), arguments.indices.contains(flag + 1) {
    DistributedNotificationCenter.default().postNotificationName(
        WidgetCommand.name, object: arguments[flag + 1], userInfo: nil, deliverImmediately: true)
    // Time for it to be sent before this process goes.
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    exit(0)
}

// `--render-widgets <png>` draws the memory and checks widgets in every style.
if let flag = arguments.firstIndex(of: "--render-widgets"), arguments.indices.contains(flag + 1) {
    exit(WidgetSheet.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--render-memory <png>` draws the memory bar in every style, at three levels of pressure.
if let flag = arguments.firstIndex(of: "--render-memory"), arguments.indices.contains(flag + 1) {
    exit(MemorySheet.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--render-checks <png>` draws the checks bar in every style and state, from sample data.
if let flag = arguments.firstIndex(of: "--render-checks"), arguments.indices.contains(flag + 1) {
    exit(ChecksSheet.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--render-checks-panel <png>` draws the checks panel, from sample data.
if let flag = arguments.firstIndex(of: "--render-checks-panel"), arguments.indices.contains(flag + 1) {
    exit(ChecksPanelPreview.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--render-watchdog <png>` draws Watchdog's panel, tile and cover, arming nothing.
if let flag = arguments.firstIndex(of: "--render-watchdog"), arguments.indices.contains(flag + 1) {
    exit(WatchdogPreview.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--checks-status` prints the open pull requests and their checks, as the Dock tile sees them.
if arguments.contains("--checks-status") {
    exit(ChecksStatus.printNow() ? 0 : 1)
}

// `--remove-slot` takes Relay's spaces out of the Dock, as the menu item does.
if arguments.contains("--remove-slot") {
    exit(DockSlot.remove() ? 0 : 1)
}

// `--fill-slot` widens a slot made by an earlier Relay to its full width, as the menu item does.
if arguments.contains("--fill-slot") {
    exit(DockSlot.fill() ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
