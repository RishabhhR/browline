# Browline

A native macOS app that turns the MacBook notch into a small dashboard: today's agenda and music, clipboard history, weather, and a file shelf.
Inspired by [boring.notch](https://theboring.name/). That project is GPL-3.0, so nothing was copied from it; all code here is original and has no third-party dependencies.

This file is the running log. Update it after each meaningful change.

## Use it

- Move the pointer to the notch to open it. Move away, or press Esc, to close.
- ⌃⌘V opens the clipboard from anywhere. Type to search, ↑ ↓ to move, Return to copy, ⌘1–9 to pick, ⌘P to pin, ⌘⌫ to delete.
- Drag a file onto the notch to put it on the shelf.
- The gear opens Settings. Opening Browline again from Applications does too. Quit is at the bottom of Settings.
- Links for Shortcuts and scripts: `browline://today`, `clipboard`, `weather`, `shelf`, `settings`, `close`.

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

- `Sources/NotchCore`: logic with no interface. Clipboard store and secret filter, forecast parsing, meeting links, countdowns, notch geometry. Covered by `Tests/`.
- `Sources/Browline/NotchController.swift`: the window, hover, keyboard, and what shows beside the closed notch.
- `Sources/Browline/*Service.swift`, `ClipboardMonitor.swift`: data sources. `*View.swift`: one per tab.
- `Resources/nowplaying.js`: reads and controls Now Playing.

## Decisions

- **Now Playing goes through `osascript`.** Since macOS 15.4 only Apple-signed programs may read it, and `osascript` is one. It uses Apple's private MediaRemote framework, so a macOS update could break it. Everything else would keep working.
- **Cover art only comes from Spotify.** Other players show their app icon, because this route returns no artwork.
- **Clipboard history is plain files**, mode 0600, in `~/Library/Application Support/Browline/Clipboard`. Not encrypted. Items marked secret (nspasteboard.org types) and copies from known password managers are skipped. Text is kept without formatting. Limits: 200 items, 30 days, 500 KB text, 20 MB image.
- **Weather is Open-Meteo**: no key. Coordinates are rounded to about 1 km before they are sent.
- **Calendar and reminders come from the Mac's own apps** (EventKit), so Google calendars need adding in System Settings, Internet Accounts.
- **Two kinds of signature.** Local builds use the development certificate, so macOS permissions survive rebuilds. Downloads must go through `package.sh`, which signs without one, because that certificate carries personal details. It refuses to package if a certificate or a home folder path is found.
- **Downloads are not notarised.** That needs a paid Apple Developer account. Until then people have to click Open Anyway.
- **The window ignores the mouse while closed**, so the menu bar beside the notch stays clickable.

## Testing without touching real data

`open --env BROWLINE_PROFILE=test ~/Applications/Browline.app` uses separate settings and history. In that mode only, `browline://test/...` can take snapshots, press keys and show sample events (see `NotchController.runTest`).

## Not built

Volume and brightness overlays, camera mirror, Bluetooth and charging alerts, lock screen widgets.

## Log

- 2026-12-25: Built 0.1.0 as **NotchDeck**. Hover with a real pointer confirmed by the owner. Fixed a stale selection when the clipboard was opened while another tab was showing.
- 2026-12-25: 0.1.0 published on GitHub, MIT licence. The disk image was tested on this Mac with a fresh profile.
- 2026-12-25: Renamed to **Browline** (0.2.0), because at least nine other notch apps are called NotchDeck. The app moves the old clipboard history and settings over on first launch. The local folder is still `notch-deck`. Added the website.
- Still not checked: drag and drop, AirDrop, paste into another app, pause and skip, Spotify covers, real calendar data, current location. Not tried on another Mac, on macOS 15 or 26, or without a notch.
