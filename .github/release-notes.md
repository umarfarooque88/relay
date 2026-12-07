## Install

1. Download **Relay-1.0.zip** below and double-click it to unzip.
2. Drag **Relay.app** into your **Applications** folder.
3. Open it. macOS blocks the first launch because Relay isn't notarized:
   open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to Relay.
   (Or in Terminal: `xattr -dr com.apple.quarantine /Applications/Relay.app`)
4. Relay asks two things:
   - **Add to Dock**: adds four blank spaces at the right end of the Dock (three for the memory bar, one for the clock) and restarts it once. If you are updating from 1.0, it asks to add just the one for the clock.
   - **Accessibility access**: turn Relay on under *Privacy & Security › Accessibility*, so it can find those spaces.

The bar and the clock then appear in the Dock. Click the bar for the full readout, click the clock to choose its face and time zone, and right-click either for the menu.

Requires **macOS 26 (Tahoe)** or later. Universal binary: Apple Silicon and Intel.
