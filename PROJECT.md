# Browline

A native macOS app that turns the MacBook notch into a small dashboard: today's agenda and music, clipboard history and snippets, weather, a file shelf, a focus timer, alerts, and coding agent status.
Inspired by [boring.notch](https://theboring.name/). That project is GPL-3.0, so nothing was copied from it; all code here is original and has no third-party dependencies.

This file is the running log. Update it after each meaningful change.

## Use it

- Move the pointer to the notch to open it. Move away, or press Esc, to close.
- ⌃⌘V opens the clipboard from anywhere. Type to search, ↑ ↓ to move, Return to copy, ⌘1–9 to pick, ⌘P to pin, ⌘⌫ to delete.
- Clipboard: ⌘Return queues a clip, ⌃⌘B pastes the next one (the shortcut is only taken while something is queued), ⌘N makes a snippet.
- Drag a file onto the notch to put it on the shelf.
- The gear opens Settings. Opening Browline again from Applications does too. Quit is at the bottom of Settings.
- Links for Shortcuts and scripts: `browline://today`, `clipboard`, `weather`, `shelf`, `focus`, `updates`, `settings`, `close`.

## Build

    ./scripts/build.sh --install     # release build into ~/Applications, then opens it
    CONFIG=debug ./scripts/build.sh  # faster, leaves it in dist/
    ./scripts/package.sh             # the .dmg for other people
    swift test

Needs Xcode. Runs on macOS 15.4 or later. Built and tried on macOS 27.0.1, MacBook Air M5 (notch 179 × 32 pt).

## Website

`site/` is plain HTML, CSS and JavaScript with no build step, live at https://browline.vercel.app (Vercel project `browline`). Deploy with `cd site && vercel deploy --prod`. The notch at the top is a small copy of the app that runs in the page; its weather and events are made up.

For each release, update the version in `Resources/Info.plist` and the `/download` address in `site/vercel.json`, then redeploy.

## Layout

- `Sources/NotchCore`: logic with no interface. Clipboard store and secret filter, forecast parsing, meeting links, countdowns, notch geometry, focus clock, reminder dates, agent events and hook file editing. Covered by `Tests/`.
- `Sources/Browline/NotchController.swift`: the window, hover, keyboard, and what shows beside the closed notch.
- `Sources/Browline/*Service.swift`, `ClipboardMonitor.swift`: data sources. `Alerts.swift`: battery, headphones, focus timer, image text. `Agents.swift`: hooks and session status. `Notifications.swift`: other apps' banners. `*View.swift`: one per tab.
- `Resources/nowplaying.js`: reads and controls Now Playing.

## Decisions

- **Now Playing goes through `osascript`.** Since macOS 15.4 only Apple-signed programs may read it, and `osascript` is one. It uses Apple's private MediaRemote framework, so a macOS update could break it. Everything else would keep working.
- **Cover art only comes from Spotify.** Other players show their app icon, because this route returns no artwork.
- **Clipboard history is plain files**, mode 0600, in `~/Library/Application Support/Browline/Clipboard`. Not encrypted. Items marked secret (nspasteboard.org types) and copies from known password managers are skipped. Text is kept without formatting. Limits: 200 items, 30 days, 500 KB text, 20 MB image.
- **Weather is Open-Meteo**: no key. Coordinates are rounded to about 1 km before they are sent.
- **Calendar and reminders come from the Mac's own apps** (EventKit), so Google calendars need adding in System Settings, Internet Accounts.
- **Two kinds of signature.** Local builds use the development certificate, so macOS permissions survive rebuilds. Downloads must go through `package.sh`, which signs without one, because that certificate carries personal details. It refuses to package if a certificate or a home folder path is found.
- **Downloads are not notarised.** That needs a paid Apple Developer account. Until then people have to click Open Anyway.
- **Agent status comes from the agents' own hooks.** Each hook runs a small script in Application Support, which runs `Browline --agent-event`, which writes one file per session. It takes about 50 ms, prints nothing (agents read hook output), and does nothing if Browline is gone. `HookFile` edits the settings file without changing its key order or numbers, and refuses a file it can't parse. Status only: approving from the notch was left out on purpose.
- **Notifications are read from the banner on screen** once a second with the Accessibility permission. There is no public way to receive them.
- **Full screen comes from a private macOS call** (`CGSCopyManagedDisplaySpaces`). Watching for the menu bar's window was tried first and is wrong on Macs that auto-hide the menu bar. If the call disappears, the notch just stays visible.
- **Headphones are noticed through the sound system**, so there is no Bluetooth prompt. Mice and keyboards are not covered.
- **The window ignores the mouse while closed**, so the menu bar beside the notch stays clickable.

## Testing without touching real data

`open --env BROWLINE_PROFILE=test ~/Applications/Browline.app` uses separate settings and history. In that mode only, `browline://test/...` can take snapshots, press keys and show sample events (see `NotchController.runTest`).

## Not built

Volume and brightness overlays, camera mirror, lock screen widgets, cloud sync, approving agents from the notch.

## Log

- 2026-12-25: Built 0.1.0 as **NotchDeck**. Hover with a real pointer confirmed by the owner. Fixed a stale selection when the clipboard was opened while another tab was showing.
- 2026-12-25: 0.1.0 published on GitHub, MIT licence. The disk image was tested on this Mac with a fresh profile.
- 2026-12-25: Renamed to **Browline** (0.2.0), because at least nine other notch apps are called NotchDeck. The app moves the old clipboard history and settings over on first launch. The local folder is still `notch-deck`. Added the website.
- 2026-12-30: 0.3.0. Clipboard pack (text in images, ordered pasting, excluded apps, snippets), hiding in full screen, focus timer, typed reminders, battery and headphone alerts, other apps' notifications, Claude Code and Codex status.
- 2026-12-30: Checked in 0.3.0: queue, snippets, image text, both shortcuts' handlers, timer, full screen on the notch display, headphone battery, a real notification banner, hook edits on a copy of real settings, and a real Claude Code run (its login had expired, so it was seen starting and failing, not finishing).
- 2026-12-30: 0.3.1. Codex caps some hooks at 3 seconds, so ours now ask for 3. Codex skips hooks until the owner approves them and tells Browline nothing, so Settings now says when nothing has arrived from Codex. To see what Codex thinks, ask `codex app-server` for `hooks/list`: each hook has a `trustStatus`.
- 2026-12-30: Codex checked end to end: a real `codex exec` run went working, finished, then left the list, and a ChatGPT app session reached finished. Hooks can be trusted in the ChatGPT app: Settings, Coding, Hooks. Two faults seen: a Codex session's name follows the folder of each command, so it jumps around; and ChatGPT app sessions record no host, so clicking one can't open the app.
- 2026-12-30: 0.3.2 fixes both. A session keeps the first folder name it reports, and when `__CFBundleIdentifier` is missing the hook walks up its parent processes to the outermost app.
- Still not checked: a real charger or headphone connection, saving a typed reminder to the real Reminders app, pasting into another app, drag and drop, AirDrop, pause and skip, Spotify covers, real calendar data, current location. Not tried on another Mac, on macOS 15 or 26, or without a notch.
