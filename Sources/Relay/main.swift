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
    private let locator = DockLocator()
    private var detailPanel: DetailPanelController?
    private var clockPanel: ClockPanelController?
    private var checksPanel: ChecksPanelController?
    private var bar: BarOverlayController?
    private var trackingTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        clock.start()
        checks.start()
        detailPanel = DetailPanelController(model: model)
        clockPanel = ClockPanelController(model: clock)
        checksPanel = ChecksPanelController(model: checks)

        let bar = BarOverlayController(model: model, clock: clock, checks: checks)
        bar.onClick = { [weak self] in self?.toggleDetails() }
        bar.onClockClick = { [weak self] in self?.toggleClockSettings() }
        bar.onChecksClick = { [weak self] in self?.toggleChecks() }
        bar.menuProvider = { [weak self] in self?.makeMenu() }
        bar.onDrop = { [weak self] x in
            // Nothing to rearrange until the slot exists and the Dock can be read.
            guard let self, DockLocator.isTrusted else { return }
            _ = self.locator.moveSlot(nearX: x)
        }
        self.bar = bar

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
        clockPanel?.hide()
        checksPanel?.hide()
        detailPanel?.toggle(above: bar?.barFrame)
    }

    @objc private func toggleClockSettings() {
        detailPanel?.hide()
        checksPanel?.hide()
        clockPanel?.toggle(above: bar?.clockFrame ?? bar?.barFrame)
    }

    @objc private func toggleChecks() {
        detailPanel?.hide()
        clockPanel?.hide()
        checksPanel?.toggle(above: bar?.checksFrame ?? bar?.barFrame)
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
        guard Setup.confirmRemoval() else { return }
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

// `--render-checks <png>` draws the checks bar in every style and state, from sample data.
if let flag = arguments.firstIndex(of: "--render-checks"), arguments.indices.contains(flag + 1) {
    exit(ChecksSheet.write(to: arguments[flag + 1]) ? 0 : 1)
}

// `--render-checks-panel <png>` draws the checks panel, from sample data.
if let flag = arguments.firstIndex(of: "--render-checks-panel"), arguments.indices.contains(flag + 1) {
    exit(ChecksPanelPreview.write(to: arguments[flag + 1]) ? 0 : 1)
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
