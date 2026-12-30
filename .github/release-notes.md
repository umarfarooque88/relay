## New in 1.2

- **Watchdog**, for when you have to leave the Mac open. Click the dog at the end of Relay's slot, record your own unlock combo and arm it. From then on, any key, click, scroll or movement of the mouse or trackpad sets off a loud alarm on the built-in speakers, at full volume even when muted, and covers every screen until your combo is typed.
  - Alarm sounds: Buzzer, Siren, Klaxon, Alarm Bell, or a sound file of your own.
  - A wait of 0, 5, 10 or 30 seconds before it arms, so you can step away.
  - It is a deterrent, not a lock: holding the power button still turns the Mac off.

## Install

1. Download **Relay-1.2.zip** below and double-click it to unzip.
2. Drag **Relay.app** into your **Applications** folder.
3. Open it. macOS blocks the first launch because Relay isn't notarized:
   open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to Relay.
   (Or in Terminal: `xattr -dr com.apple.quarantine /Applications/Relay.app`)
4. Relay asks two things:
   - **Add to Dock**: adds eight blank spaces at the right end of the Dock (three for the memory bar, one for the clock, three for the pull request checks, one for Watchdog) and restarts it once. If you are updating, it asks to add just the ones that are new.
   - **Accessibility access**: turn Relay on under *Privacy & Security › Accessibility*, so it can find those spaces and so Watchdog can watch the keyboard and mouse while it is armed.

Click the memory bar for the full readout, the clock to choose its face and time zone, the checks bar for every check on your pull request, and the dog for Watchdog; right-click any of them for the menu.

The checks bar reads your pull requests through the [GitHub CLI](https://cli.github.com). Install it and run `gh auth login` once; until then the bar says what it is waiting for.

Requires **macOS 26 (Tahoe)** or later. Universal binary: Apple Silicon and Intel.
