<p align="center">
  <img src="docs/screenshots/icon.png" width="128" alt="Relay icon">
</p>

<h1 align="center">Relay</h1>

<p align="center">
  Live memory pressure and CPU usage, a world clock and your pull request checks, right inside the macOS Dock.<br>
  <a href="https://github.com/umarfarooque88/relay/releases/latest"><b>Download Relay for macOS</b></a>
</p>

<img src="docs/screenshots/dock-dark.png" alt="The Relay bar showing memory pressure at the right-hand end of a dark macOS Dock, next to the Trash">

<img src="docs/screenshots/dock-light.png" alt="The Relay bar showing memory pressure at the right-hand end of a light macOS Dock, next to the Trash">

Relay puts a Liquid Glass bar in your Dock that shows memory pressure and CPU usage, each as a number and a running graph, and a clock beside it that can be set to any city and wear any of sixteen faces. Click the bar to open the full readout above it, with the same breakdown as Activity Monitor's memory footer; click the clock to choose its face and time zone. A second bar follows the checks running on your GitHub pull requests: how many are done, and how long they have taken. Relay has no window and no Dock icon of its own; the two bars and the clock are all there is.

## The memory dock

<p align="center">
  <img src="docs/screenshots/preview-dark.png" width="400" alt="Relay readout and Dock bar, dark appearance">
</p>
<p align="center">
  <img src="docs/screenshots/preview-light.png" width="400" alt="Relay readout and Dock bar, light appearance">
</p>

- **The bar** sits on three blank spacer tiles at the right-hand end of the Dock, with the clock on a fourth, the checks bar on three more and Watchdog on an eighth. They follow the Dock as apps open and quit. To move them, drag the icons on either side across them, as you would rearrange any Dock icons; or choose **Move in Dock** from the right-click menu, which restarts the Dock once.
- **The readout** rises from the bar when you click it:
  - **Memory Pressure**: percentage, level (Normal / Warning / Critical) and a 90-second graph
  - **Memory Used** out of installed memory, as one bar split into App Memory, Wired Memory, Compressed and Cached Files
  - **CPU Usage**: percentage of all cores, level (Normal / Busy from 70% / Maxed Out from 90%), a 90-second graph, the User and System shares, and the load average
  - **Swap Used**
- **Live**: Relay reads the kernel every 0.5 s and updates immediately when the pressure level changes.
- **Matches Activity Monitor**: the figures use the same formulas, checked against Activity Monitor on macOS 26.
- **Six styles**, each drawn in code and chosen under **Style** in the readout. Relay is Liquid Glass. Three are scenes in which the last minute and a half is the landscape: Aurora (a curtain of light over a night sky), Tide (swells with foam on the crest) and Dusk (hills against the last of the light). Two are instruments drawn as objects: Panel Meter (a moving-coil meter with a needle over a printed card and an overload lamp) and Display (a liquid-crystal instrument with segment figures). Each changes colour at a warning and when pressure is critical.
- **Right-click menu**: Show or Hide Details, Open Activity Monitor, Clock Face and Time Zone, Pull Request Checks, Watchdog, Arm Watchdog, Open at Login, Remove from Dock, Quit.

## The clock

<img src="docs/screenshots/faces.png" alt="The sixteen clock faces, large and at Dock size on a dark and a light Dock">

<p align="center">
  <img src="docs/screenshots/clock-panel-dark.png" width="560" alt="The clock's panel in dark appearance: the gallery of faces on the left, the time zone search on the right">
</p>
<p align="center">
  <img src="docs/screenshots/clock-panel-light.png" width="560" alt="The clock's panel in light appearance">
</p>

- **Sixteen faces**, each drawn in code as a live Dock tile, from as many design traditions: Relay (Liquid Glass), Bahnhof (the Swiss railway clock), Ulm (Braun), Dessau (Bauhaus), Deco, Diver, Material, Memphis, Orbit (activity rings), Split-Flap, Nixie, Quartz (1980s LCD), Grotesk (Swiss typography), Editorial, Terminal and Outrun.
- **Any city, any time zone**: type a city, a country, a zone name (`America/Chicago`), an abbreviation (`PST`) or an offset (`UTC+5:30`). Every time zone and a few hundred large cities are built in and work offline; any other city is looked up through Apple Maps, which means what you type in the search field is sent to Apple.
- **Label**: the clock is captioned with the city's name unless you give it your own (`us-ca`, `HQ`, `Mum`).
- **12-hour or 24-hour**, following your Mac's setting until you choose otherwise.
- **Click the clock** to open the gallery; click a face to wear it. The panel closes when you click anywhere else or press Escape.

## The checks

<img src="docs/screenshots/checks.png" alt="The checks bar in its ten styles, each shown with checks running, failed, passed, and with no pull request open">

<p align="center">
  <img src="docs/screenshots/checks-panel-dark.png" width="384" alt="The checks panel in dark appearance: the pull request, a ring of its checks, the time taken, and each check with its own time">
</p>
<p align="center">
  <img src="docs/screenshots/checks-panel-light.png" width="384" alt="The checks panel in light appearance">
</p>

- **Live**: the bar shows the pull request, how many of its checks are done, and the time they have taken so far, counting up by the second. When they finish it shows a tick or a cross and the total.
- **Every check**: click the bar for the list, failures first, each with how long it took. Click a check to open its page on GitHub.
- **Several pull requests**: the bar follows the one that needs you most (running, then failed, then passed). The button at the top of the panel switches to another, and the bar follows your choice until that pull request closes.
- **Ten styles**, each drawn in code: Relay (Liquid Glass), Orbit (an activity ring), Pipeline (a workflow graph), Gauge (the whole bar as a progress bar), Terminal, Grotesk, two scenes, Aurora (a beam of light across a night sky) and Horizon (a sun that rises as checks pass), and two drawn as objects: Lamp Panel (a brushed plate with a jewel lamp for every check and a red timer) and Stopwatch (a liquid-crystal display). Choose one under **Style** in the panel.
- **Your open pull requests in any repository, and everyone's in the eight repositories you pushed to most recently**, read through the [GitHub CLI](https://cli.github.com). Your own come first; the panel names the author of the others. Install the CLI and run `gh auth login` once. Relay never sees or stores a token: it asks `gh` for those pull requests and their checks, every 10 seconds while checks run and once a minute otherwise.
- **Choose what to watch**: under **Repos** in the panel, narrow the list to one owner and tick up to twelve repositories. Relay then shows every open pull request in those and nothing else. The menu beside the owner's picks one person to see only their pull requests. **Clear** goes back to your own and your recent repositories.
- **Time taken** counts the time checks were waiting or running. If one job is run again hours later, the hours between are not counted.

## Watchdog

<img src="docs/screenshots/watchdog.png" alt="Watchdog's panel with its unlock combo, alarm sound and wait before arming, its Dock tile, and the red screen anyone who touches the Mac sees">

For when you have to leave the Mac open. Arm Watchdog and walk away: from then on, any key, click, scroll or movement of the mouse or trackpad sets off a loud alarm and covers every screen, until your own key combination is typed.

- **Click its tile** (the shield, at the end of Relay's slot) for the panel; **Arm Watchdog** there or in the right-click menu. The tile counts down while arming, turns green when armed and red when ringing.
- **Unlock combo**: click **Record** and press the keys, which must include ⌃, ⌥ or ⌘. Watchdog cannot be armed until you have one, and there is no default. Typing it while armed turns Watchdog off without a sound; while ringing, it is the only thing that stops the alarm. It only counts typed on its own: after any wrong key, let go of every key and type it again, so mashing the keyboard never stops the alarm.
- **Alarm**: Buzzer, Siren, Klaxon or Alarm Bell, made in code, or any sound file of your own. ▶ plays two seconds of it at your normal volume.
- **Loud**: it plays through the Mac's built-in speakers whatever else is plugged in, unmuted and at the **Alarm volume** you set in the panel (100% unless you choose less), and puts their volume back afterwards.
- **Wait before arming**: 0, 5, 10 or 30 seconds to step away.
- **Six styles** for the tile, chosen under **Style** in the panel: Relay (a coloured shield), Glass (the shield alone on the Dock's glass), Terminal, Lamp (a jewel lamp on a dark plate), Display (a liquid-crystal panel) and Grotesk (one bold word over a bar of colour). Each shows off, the countdown, armed and ringing.
- **Locked while armed**: every key, click and gesture is kept from the rest of the Mac, the volume keys included, and the Mac is kept from sleeping. Touching the modifier keys alone does not count, so the combo can always be typed.
- **Limits**: it is a deterrent, not a lock. Holding the power button still turns the Mac off, and closing a laptop's lid still puts it to sleep. Watchdog will not arm while a password field has the keyboard, since macOS then hides keystrokes from every app and the combo could not be read.

## Widgets

<img src="docs/screenshots/widgets.png" alt="The memory widget in its six styles and the checks widget in its ten, each a square covered edge to edge by its style">

Double-click the memory bar, the clock or the checks bar and it lifts out of the Dock to stand on the screen as a square widget, above other windows and on every desktop. A widget wears the style chosen for its bar, over the whole of it: the bar across the top, its sky or plate or glass on down beneath, and written on that what the Dock has no room for. For memory that is how much is in use and what it is made of; for checks, the pull request's title and its checks by name. A faint outline keeps the widget's place in the Dock while it is out.

Drag a widget to move it, and drag its right-hand edge to make it larger or smaller; it stays square. Double-click it, or its outline in the Dock, and it goes back. Relay remembers where each widget was left.

## Install

Requires **macOS 26 (Tahoe)** or later. The app is a universal binary for Apple Silicon and Intel.

1. Download **Relay-1.3.2.zip** from the [latest release](https://github.com/umarfarooque88/relay/releases/latest) and unzip it.
2. Drag **Relay.app** into **Applications**.
3. Open it. Relay isn't notarized yet, so macOS blocks the first launch. To allow it, go to **System Settings › Privacy & Security** and click **Open Anyway**, or run this in Terminal:
   ```sh
   xattr -dr com.apple.quarantine /Applications/Relay.app
   ```
4. Relay then asks for two things:
   - **Add to Dock**: adds eleven blank spaces to the Dock (three for memory, three for the CPU, one for the clock, three for the checks, one for Watchdog) and restarts it once.
   - **Accessibility access**: macOS only tells an app where Dock items are if the app has this permission. Watchdog also uses it to watch the keyboard and mouse while it is armed. Turn on Relay under *Privacy & Security › Accessibility*.

If you decline either one, Relay waits in the corner of the screen, and both steps stay available in its right-click menu.

**Updating:** the slot made by 1.0 has three spaces, 1.1's has seven and 1.2's eight. Relay offers to add what is missing (the CPU bar, the clock, the checks and Watchdog) the first time it opens; until then the rest runs as before, without them.

**Uninstall:** right-click the bar, choose **Remove from Dock and Quit…**, then delete Relay.app.

## Build from source

You need macOS 26 and Xcode 26 (Swift 6.2).

```sh
./build.sh          # builds build/Relay.app and build/Relay-1.3.2.zip
swift test          # runs the MemoryKit, ClockKit, PRKit and WatchdogKit tests
```

`build.sh` builds a universal release binary, has the app draw its own icon into an `.icns`, wraps it all in an app bundle and signs it. If your keychain has a certificate named **Relay Local Signing**, it is used, which keeps the Accessibility permission across rebuilds; otherwise the app is signed ad hoc.

The binary also accepts some command-line flags:

| Flag | What it does |
| --- | --- |
| `--render-preview <png> [--light] [--high]` | Draws the bar and readout to an image (how the screenshots above were made) |
| `--render-faces <png> [--time 21:05:07] [--label Tokyo] [--24h] [--face <id> [--size 240] [--light]]` | Draws every clock face, or one of them alone, to an image |
| `--render-clock-panel <png> [--face <id>] [--place <city>] [--query <text>] [--light]` | Draws the clock's panel to an image |
| `--render-icon <png>` | Draws the 1024 px app icon |
| `--open-at-login on\|off\|status` | Turns open at login on or off, or prints whether it's on |
| `--move-slot <x>` | Moves the Dock slot near screen position x |
| `--remove-slot` | Takes Relay's spacers out of the Dock |
| `--render-widgets <png> [--light]` | Draws the memory and checks widgets in every style |
| `--toggle-widget bar\|clock\|checks` | Does what a double-click on that piece does, in the Relay that is running |
| `--render-memory <png> [--light]` | Draws the memory bar in every style, at normal, warning and critical pressure |
| `--render-checks <png> [--light]` | Draws the checks bar in every style and state, from sample pull requests |
| `--render-checks-panel <png> [--styles] [--style <id>] [--light]` | Draws the checks panel, or its gallery of styles |
| `--render-watchdog <png> [--light]` | Draws Watchdog's panel, tile and cover to an image, arming nothing |
| `--demo-checks` | Runs Relay with sample pull requests in place of your own, to try the checks bar |
| `--checks-status` | Prints your open pull requests and their checks, as the bar sees them |
| `--fill-slot` | Adds the spaces a slot made by an earlier Relay is missing |

## Releasing

Releases are built on this Mac, not on GitHub's runners (the Release workflow is disabled), so they are signed with the local certificate and keep the same signature from one release to the next. Update `CFBundleShortVersionString` in `build.sh`, then:

```sh
./build.sh
git tag v1.3.2 && git push origin v1.3.2
gh release create v1.3.2 build/Relay-1.3.2.zip --title "Relay v1.3.2" --notes-file .github/release-notes.md
```

## How it works

| Path | Role |
| --- | --- |
| `Sources/MemoryKit` | Reads memory and processor statistics from the kernel (`host_statistics64`, `host_statistics`, `sysctl`) and turns them into Activity Monitor's figures. Has no UI, so it can be tested on its own. |
| `Sources/ClockKit` | The clock without its looks: the time in a zone, the catalog of places and its search, the saved settings. Has no UI either. |
| `Sources/PRKit` | Pull requests and their checks without their looks: reading GitHub's answer, progress, the time taken, which one matters most. Has no UI either. |
| `Sources/Relay/BarOverlay.swift` | The memory bar, the clock tile and the checks bar: a borderless panel one level above the Dock, laid over the spacer slot |
| `Sources/Relay/ChecksModel.swift` | Asks GitHub through `gh`, away from the main thread, and keeps the answer up to date |
| `Sources/Relay/ChecksBar.swift`, `ChecksStyles.swift` | The checks bar and its styles. A style draws on a canvas 48 units tall, as a clock face does on its square. |
| `Sources/Relay/ChecksPanel.swift` | The checks panel: the list of checks, the pull request switcher and the gallery of styles |
| `Sources/Relay/DockLocator.swift` | Installs and removes the spacer slot, and finds it in the Dock through the Accessibility API |
| `Sources/Relay/DockPanel.swift`, `PanelView.swift` | The detail readout (SwiftUI on Liquid Glass) |
| `Sources/Relay/Faces` | The clock faces. `FaceKit.swift` is the drawing surface they share (a 48-unit square, so one description draws at any size); the faces themselves are in `AnalogFaces.swift` and `DigitalFaces.swift`. |
| `Sources/Relay/ClockPanel.swift`, `PlaceSearch.swift` | The clock's panel: the gallery of faces, and the city search (catalog first, then Apple Maps) |
| `Sources/Relay/ClockModel.swift` | The clock's settings and its tick, on the second |
| `Sources/Relay/RisingPanel.swift` | How both panels open above the Dock and close again |
| `Sources/Relay/Sparkline.swift` | The pressure graph, drawn the same way in the bar and in the readout |
| `Sources/Relay/Setup.swift` | First-run prompts and open at login |
