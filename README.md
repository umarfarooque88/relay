<p align="center">
  <img src="docs/screenshots/icon.png" width="128" alt="Relay icon">
</p>

<h1 align="center">Relay</h1>

<p align="center">
  Live memory pressure and a world clock, right inside the macOS Dock.<br>
  <a href="https://github.com/umarfarooque88/relay/releases/latest"><b>Download Relay for macOS</b></a>
</p>

<img src="docs/screenshots/dock-dark.png" alt="The Relay bar showing memory pressure at the right-hand end of a dark macOS Dock, next to the Trash">

<img src="docs/screenshots/dock-light.png" alt="The Relay bar showing memory pressure at the right-hand end of a light macOS Dock, next to the Trash">

Relay puts a Liquid Glass bar in your Dock that shows memory pressure as a number and a running graph, and a clock beside it that can be set to any city and wear any of sixteen faces. Click the bar to open the full readout above it, with the same breakdown as Activity Monitor's memory footer; click the clock to choose its face and time zone. Relay has no window and no Dock icon of its own; the bar and the clock are all there is.

## The memory dock

<p align="center">
  <img src="docs/screenshots/preview-dark.png" width="400" alt="Relay readout and Dock bar, dark appearance">
</p>
<p align="center">
  <img src="docs/screenshots/preview-light.png" width="400" alt="Relay readout and Dock bar, light appearance">
</p>

- **The bar** sits on three blank spacer tiles at the right-hand end of the Dock, with the clock on a fourth. They follow the Dock as apps open and quit, and you can drag them to another spot.
- **The readout** rises from the bar when you click it:
  - **Memory Pressure**: percentage, level (Normal / Warning / Critical) and a 90-second graph
  - **Memory Used** out of installed memory, as one bar split into App Memory, Wired Memory, Compressed and Cached Files
  - **Swap Used**
- **Live**: Relay reads the kernel every 0.5 s and updates immediately when the pressure level changes.
- **Matches Activity Monitor**: the figures use the same formulas, checked against Activity Monitor on macOS 26.
- **Right-click menu**: Show or Hide Details, Open Activity Monitor, Clock Face and Time Zone, Open at Login, Remove from Dock, Quit.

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

## Install

Requires **macOS 26 (Tahoe)** or later. The app is a universal binary for Apple Silicon and Intel.

1. Download **Relay-1.0.zip** from the [latest release](https://github.com/umarfarooque88/relay/releases/latest) and unzip it.
2. Drag **Relay.app** into **Applications**.
3. Open it. Relay isn't notarized yet, so macOS blocks the first launch. To allow it, go to **System Settings › Privacy & Security** and click **Open Anyway**, or run this in Terminal:
   ```sh
   xattr -dr com.apple.quarantine /Applications/Relay.app
   ```
4. Relay then asks for two things:
   - **Add to Dock**: adds four blank spaces to the Dock (three for the bar, one for the clock) and restarts it once.
   - **Accessibility access**: macOS only tells an app where Dock items are if the app has this permission. Turn on Relay under *Privacy & Security › Accessibility*.

If you decline either one, Relay waits in the corner of the screen, and both steps stay available in its right-click menu.

**Updating from 1.0:** the slot made by 1.0 has three spaces. Relay offers to add the fourth for the clock the first time it opens; until then the bar runs as before, without the clock.

**Uninstall:** right-click the bar, choose **Remove from Dock and Quit…**, then delete Relay.app.

## Build from source

You need macOS 26 and Xcode 26 (Swift 6.2).

```sh
./build.sh          # builds build/Relay.app and build/Relay-1.0.zip
swift test          # runs the MemoryKit and ClockKit tests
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
| `--add-clock-space` | Adds the clock's space to a three-space slot made by 1.0 |

## Releasing

Pushing a version tag builds the app on a macOS runner and publishes a GitHub Release with the zip and freshly rendered screenshots:

```sh
git tag v1.1 && git push origin v1.1
```

Update `CFBundleShortVersionString` in `build.sh` to match the tag.

## How it works

| Path | Role |
| --- | --- |
| `Sources/MemoryKit` | Reads memory statistics from the kernel (`host_statistics64`, `sysctl`) and turns them into Activity Monitor's figures. Has no UI, so it can be tested on its own. |
| `Sources/ClockKit` | The clock without its looks: the time in a zone, the catalog of places and its search, the saved settings. Has no UI either. |
| `Sources/Relay/BarOverlay.swift` | The Dock bar and the clock tile: a borderless panel one level above the Dock, laid over the spacer slot |
| `Sources/Relay/DockLocator.swift` | Installs and removes the spacer slot, and finds it in the Dock through the Accessibility API |
| `Sources/Relay/DockPanel.swift`, `PanelView.swift` | The detail readout (SwiftUI on Liquid Glass) |
| `Sources/Relay/Faces` | The clock faces. `FaceKit.swift` is the drawing surface they share (a 48-unit square, so one description draws at any size); the faces themselves are in `AnalogFaces.swift` and `DigitalFaces.swift`. |
| `Sources/Relay/ClockPanel.swift`, `PlaceSearch.swift` | The clock's panel: the gallery of faces, and the city search (catalog first, then Apple Maps) |
| `Sources/Relay/ClockModel.swift` | The clock's settings and its tick, on the second |
| `Sources/Relay/RisingPanel.swift` | How both panels open above the Dock and close again |
| `Sources/Relay/Sparkline.swift` | The pressure graph, drawn the same way in the bar and in the readout |
| `Sources/Relay/Setup.swift` | First-run prompts and open at login |
