## New in 1.3.2

- **Watchdog's combo can no longer be hit by mashing the keyboard.** Pressing other keys together with the combo used to stop the alarm. Now any wrong key spoils the attempt until every key is let go, and only the combo typed on its own stops the alarm.

## New in 1.3.1

- **Styles for Watchdog's tile**: Relay, Glass, Terminal, Lamp, Display and Grotesk, chosen under **Style** in Watchdog's panel. Each shows off, the countdown, armed and ringing.
- Releases are now built and signed on the developer's Mac, so the Accessibility switch keeps working from this release to the next.

## New in 1.3

- **CPU usage** in the Dock: a second bar beside the memory bar, with the percentage of all cores and a 90-second graph. Click it for the readout, now with CPU Usage under the memory figures: the level (Normal, Busy from 70%, Maxed Out from 90%), the User and System shares and the load average. If you are updating, Relay asks to add the three spaces it needs, which restarts the Dock once.

## New in 1.2.1

- **Relay finds its place in the Dock after an update.** macOS ties the Accessibility switch to the version it was turned on for, so after an update it still looked on but did nothing, and Relay waited beside the Dock. Relay now clears that dead switch when it opens: turn Relay on once in *Privacy & Security › Accessibility* and it moves into the Dock.
- **Quitting no longer restarts the Dock.** Remove from Dock and Quit now offers **Just Quit**, which keeps Relay's spaces, so nothing restarts now or when you open it again.
- **Alarm volume** in Watchdog's panel: choose how loud the alarm rings, from 10% to 100%. It still rings even when the Mac is muted.
- Watchdog's tile is a shield.

## New in 1.2

- **Watchdog**, for when you have to leave the Mac open. Click the shield at the end of Relay's slot, record your own unlock combo and arm it. From then on, any key, click, scroll or movement of the mouse or trackpad sets off a loud alarm on the built-in speakers, at full volume even when muted, and covers every screen until your combo is typed.
  - Alarm sounds: Buzzer, Siren, Klaxon, Alarm Bell, or a sound file of your own.
  - A wait of 0, 5, 10 or 30 seconds before it arms, so you can step away.
  - It is a deterrent, not a lock: holding the power button still turns the Mac off.

## Install

1. Download **Relay-1.3.2.zip** below and double-click it to unzip.
2. Drag **Relay.app** into your **Applications** folder.
3. Open it. macOS blocks the first launch because Relay isn't notarized:
   open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to Relay.
   (Or in Terminal: `xattr -dr com.apple.quarantine /Applications/Relay.app`)
4. Relay asks two things:
   - **Add to Dock**: adds eleven blank spaces at the right end of the Dock (three for the memory bar, three for the CPU bar, one for the clock, three for the pull request checks, one for Watchdog) and restarts it once. If you are updating, it asks to add just the ones that are new.
   - **Accessibility access**: turn Relay on under *Privacy & Security › Accessibility*, so it can find those spaces and so Watchdog can watch the keyboard and mouse while it is armed.

Click the memory or CPU bar for the full readout, the clock to choose its face and time zone, the checks bar for every check on your pull request, and the shield for Watchdog; right-click any of them for the menu.

The checks bar reads your pull requests through the [GitHub CLI](https://cli.github.com). Install it and run `gh auth login` once; until then the bar says what it is waiting for.

Requires **macOS 26 (Tahoe)** or later. Universal binary: Apple Silicon and Intel.
