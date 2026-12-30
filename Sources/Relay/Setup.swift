import AppKit
import ServiceManagement

/// The things Relay needs before it can sit in the Dock, asked for in plain words the
/// first time (and any later time one of them is missing). Declining leaves Relay running
/// with what it has - in the corner of the screen, or in the Dock without its newer pieces - and
/// the same steps in its right-click menu.
@MainActor
enum Setup {
    static func runIfNeeded() {
        if !DockSlot.isInstalled {
            offerSlot()
        } else if DockSlot.missingSpaces > 0 {
            offerMissingSpaces()
        }
        if !DockLocator.isTrusted {
            DockLocator.forgetStaleTrust()
            offerAccess()
        }
    }

    private static func offerSlot() {
        let alert = NSAlert()
        alert.messageText = "Give Relay a place in the Dock"
        alert.informativeText = """
            Relay sits inside the Dock, on eight blank spaces at its right-hand end: three \
            for the memory bar, one for the clock, three for your pull request checks and one \
            for Watchdog, which guards the Mac while you are away. \
            Adding them restarts the Dock once, which takes a couple of seconds. \
            You can take Relay out again at any time from its right-click menu.
            """
        alert.addButton(withTitle: "Add to Dock")
        alert.addButton(withTitle: "Not Now")
        if present(alert) == .alertFirstButtonReturn {
            DockSlot.install()
        }
    }

    /// What a slot made by an earlier Relay is missing, for the menu item and the alert.
    static var missingPieces: String {
        switch DockSlot.missingSpaces {
        case 5...: "Clock, Checks and Watchdog"
        case 2...: "Checks and Watchdog"
        default: "Watchdog"
        }
    }

    /// For a slot made before Relay had a clock, checks or Watchdog.
    private static func offerMissingSpaces() {
        let missing = DockSlot.missingSpaces
        let pieces =
            switch missing {
            case 5...: "a clock, the checks running on your pull requests and Watchdog"
            case 2...: "the checks running on your pull requests and Watchdog"
            default: "Watchdog"
            }
        let alert = NSAlert()
        alert.messageText = "Make room for \(missingPieces)"
        alert.informativeText = """
            Relay now shows \(pieces), beside the memory bar on \(missing) more blank \
            space\(missing == 1 ? "" : "s") in the Dock. Watchdog guards the Mac while you are away. \
            Adding them restarts the Dock once, which takes a couple of seconds.
            """
        alert.addButton(withTitle: "Add \(missingPieces) to Dock")
        alert.addButton(withTitle: "Not Now")
        if present(alert) == .alertFirstButtonReturn {
            DockSlot.fill()
        }
    }

    private static func offerAccess() {
        let alert = NSAlert()
        alert.messageText = "Let Relay find its place"
        alert.informativeText = """
            macOS only tells an app where things are in the Dock if the app has Accessibility \
            access. Relay uses it for that, and Watchdog uses it to watch the keyboard and mouse while it \
            is armed. In System Settings, under \
            Privacy & Security › Accessibility, turn on Relay. After an update, macOS needs \
            it turned on again: the old switch only counted for the old version.
            """
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Later")
        if present(alert) == .alertFirstButtonReturn {
            openAccessibilitySettings()
        }
    }

    static func openAccessibilitySettings() {
        // Registers Relay in the list, so there is a switch to turn on.
        DockLocator.requestTrust()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Asks before taking Relay out of the Dock. Returns whether the user agreed.
    enum Removal { case remove, quit, cancel }

    /// Taking the spaces out restarts the Dock, and putting them back next time restarts it
    /// again, so quitting and keeping them is offered first.
    static func confirmRemoval() -> Removal {
        let alert = NSAlert()
        alert.messageText = "Remove Relay from the Dock?"
        alert.informativeText = """
            To close Relay for now, choose Just Quit: its spaces stay in the Dock and nothing \
            restarts, now or when you open it again. Remove and Quit takes the spaces out, which \
            restarts the Dock, and Relay no longer opens at login.
            """
        alert.addButton(withTitle: "Just Quit")
        alert.addButton(withTitle: "Remove and Quit")
        alert.addButton(withTitle: "Cancel")
        switch present(alert) {
        case .alertFirstButtonReturn: return .quit
        case .alertSecondButtonReturn: return .remove
        default: return .cancel
        }
    }

    /// Relay is never the active app, so an alert has to be brought forward explicitly.
    private static func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        alert.window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }
}

/// Whether macOS opens Relay when the user logs in.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns whether the change was accepted.
    @discardableResult
    static func set(_ isOn: Bool) -> Bool {
        do {
            if isOn {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}
