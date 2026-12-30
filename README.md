# Browline

Your notch remembers what you copied. Clipboard history, snippets, today's agenda, music, weather, a file shelf, a focus timer, alerts and coding agent status, in the notch of your MacBook.

**[browline.vercel.app](https://browline.vercel.app)** has a demo you can try in the browser.

![The clipboard, updates and focus tabs](docs/screenshot.png)

## Install

You need a Mac with Apple silicon and macOS 15.4 or later. On a Mac without a notch, it opens from the top centre of the screen.

1. Download the `.dmg` from the [latest release](https://github.com/RishabhhR/browline/releases/latest), open it, and drag Browline to Applications.
2. Open Browline. macOS will say it can't check the app, because it isn't notarised by Apple.
3. Go to System Settings → Privacy & Security, scroll down, and click **Open Anyway**. You only do this once per version.

## Use

- Move the pointer to the notch to open it. Move away, or press Esc, to close.
- **⌃⌘V** opens your clipboard from anywhere. Type to search, ↑ ↓ to move, Return to copy, ⌘1–9 to pick, ⌘P to pin, ⌘⌫ to delete.
- **Paste several things in order:** click the stack button in the clipboard, copy things one after another, then press **⌃⌘B** for each paste. ⌘Return adds an older clip to the queue. Without the Accessibility permission, ⌃⌘B puts the next one on the clipboard and you press ⌘V.
- **Snippets:** the bookmark button shows text you've saved by name. ⌘N makes a new one.
- Images can be found by the words in them. The first one can take half a minute while macOS loads its text reader.
- On the Today tab, type a reminder like "Call Sam tomorrow at 5pm" and press Return.
- Drag files onto the notch to park them, then drag them out or AirDrop them.
- The gear opens Settings, where you can open Browline at login, choose calendars and alerts, or quit.
- Browline hides while an app is full screen on the notch's display. ⌃⌘V still works.

### Coding agents

In Settings, turn on **Show Claude Code** or **Show Codex**. The Updates tab then lists each session as working, finished or needing you, and an alert drops down when one needs you. This adds hooks to `~/.claude/settings.json` or `~/.codex/hooks.json`, keeps a backup beside the file, and removes them when you turn it off. Codex ignores new hooks until you approve them: start `codex` in a terminal. It may ask whether you trust the folder first. The hooks question comes after that: choose **Trust all and continue**, or type `/hooks` to look at them first. Browline only shows the status. It can't approve anything.

### Notifications from other apps

Off by default. macOS has no direct way to share these, so Browline reads each banner as it appears, which needs the Accessibility permission. Apps whose banners are turned off, or silenced by a Focus, don't show up.

Calendar, location and other permissions are only asked for when you turn on the feature that needs them.

## Privacy

- **Clipboard history starts as soon as you open the app.** It stays on your Mac, in a folder only your account can read, and is not encrypted. Items are removed after 30 days unless pinned. You can turn it off, clear it, or change the limits in Settings.
- Copies marked as secret, or made while a common password manager is in front, are not saved.
- Text in images is read on your Mac. Snippets are saved in the same private folder.
- Notifications are kept in memory until you quit, and never saved or sent.
- For coding agents, Browline stores the project folder's name, the status and the app it runs in. It never stores prompts, replies or code.
- For weather, your location rounded to about 1 km, or the city you pick, goes to [Open-Meteo](https://open-meteo.com). If you use your location, Apple looks up the place name.
- There are no accounts, analytics or tracking.

## Known limits

- Music uses a private Apple feature, so a macOS update could break it. Cover art is only fetched for Spotify.
- Clips are kept as plain text, without formatting.
- After updating, macOS may ask for permissions again.

## Build it yourself

With Xcode installed, run `./scripts/build.sh --install`. See [PROJECT.md](PROJECT.md) for how it works.

Inspired by [boring.notch](https://theboring.name/). Not affiliated with it, and none of its code is used. Weather data by [Open-Meteo](https://open-meteo.com), CC BY 4.0.

## Licence

[MIT](LICENSE)

Browline was called NotchDeck in version 0.1.0.
