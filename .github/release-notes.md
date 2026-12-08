## New in 1.1

- **World clock** in the Dock, with a choice of faces and time zones.
- **Pull request checks** in the Dock: live progress and time taken for every open pull request in the repositories you watch.
- **Widgets**: double-click any piece to lift it out of the Dock as a square widget you can move and resize; double-click it again to send it back.
- **Styles** for the memory bar and the checks bar.

## Install

1. Download **Relay-1.1.zip** below and double-click it to unzip.
2. Drag **Relay.app** into your **Applications** folder.
3. Open it. macOS blocks the first launch because Relay isn't notarized:
   open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to Relay.
   (Or in Terminal: `xattr -dr com.apple.quarantine /Applications/Relay.app`)
4. Relay asks two things:
   - **Add to Dock**: adds seven blank spaces at the right end of the Dock (three for the memory bar, one for the clock, three for the pull request checks) and restarts it once. If you are updating from 1.0, it asks to add just the four that are new.
   - **Accessibility access**: turn Relay on under *Privacy & Security › Accessibility*, so it can find those spaces.

The memory bar, the clock and the checks bar then appear in the Dock. Click the memory bar for the full readout, the clock to choose its face and time zone, and the checks bar for every check on your pull request; right-click any of them for the menu.

The checks bar reads your pull requests through the [GitHub CLI](https://cli.github.com). Install it and run `gh auth login` once; until then the bar says what it is waiting for.

Requires **macOS 26 (Tahoe)** or later. Universal binary: Apple Silicon and Intel.
