# Browline

Your notch remembers what you copied. Clipboard history, today's agenda, music, weather and a shelf for files, in the notch of your MacBook.

**[browline.vercel.app](https://browline.vercel.app)** has a demo you can try in the browser.

![The clipboard and weather tabs](docs/screenshot.png)

## Install

You need a Mac with Apple silicon and macOS 15.4 or later. On a Mac without a notch, it opens from the top centre of the screen.

1. Download the `.dmg` from the [latest release](https://github.com/RishabhhR/browline/releases/latest), open it, and drag Browline to Applications.
2. Open Browline. macOS will say it can't check the app, because it isn't notarised by Apple.
3. Go to System Settings → Privacy & Security, scroll down, and click **Open Anyway**. You only do this once per version.

## Use

- Move the pointer to the notch to open it. Move away, or press Esc, to close.
- **⌃⌘V** opens your clipboard from anywhere. Type to search, ↑ ↓ to move, Return to copy, ⌘1–9 to pick, ⌘P to pin, ⌘⌫ to delete.
- Drag files onto the notch to park them, then drag them out or AirDrop them.
- The gear opens Settings, where you can open Browline at login, choose calendars, or quit.

Calendar, location and other permissions are only asked for when you turn on the feature that needs them.

## Privacy

- **Clipboard history starts as soon as you open the app.** It stays on your Mac, in a folder only your account can read, and is not encrypted. Items are removed after 30 days unless pinned. You can turn it off, clear it, or change the limits in Settings.
- Copies marked as secret, or made while a common password manager is in front, are not saved.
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
