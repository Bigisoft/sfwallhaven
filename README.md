# sfwallhaven - fresh wallpapers from Wallhaven, automatically

**Made for Jolla phones running Sailfish OS.** Tested on the Jolla Phone (2026) with Sailfish OS 5.2.

## What it does for you

sfwallhaven changes your phone's wallpaper (the home and lock screen picture, called the ambience on Sailfish) on a schedule, using pictures from [Wallhaven](https://wallhaven.cc), a large community wallpaper site.

- Pick how often: every 30 minutes, every few hours, or once a day.
- Pick what you like: search words, categories, sorting such as random or most popular, and portrait pictures that fit the phone.
- It downloads the next pictures in advance on Wi-Fi, so changes are instant and use no mobile data.
- Keep the ones you love: favorite them, save them to your Gallery, or keep one as a permanent ambience.
- Never see a picture again with one tap, and browse your last 100 wallpapers.

Everything is set in the **Wallhaven** app in your app grid. By default only safe-for-work pictures are used; mature content needs your own Wallhaven API key.

## Install

You need a Jolla phone with Sailfish OS 5.x and **Developer mode** turned on (Settings > Developer tools) with a root password set. Then, in the Terminal app:

```sh
cd ~/Downloads
curl -LO https://github.com/Bigisoft/sfwallhaven/releases/latest/download/sfwallhaven-aarch64.tar.gz
tar xzf sfwallhaven-aarch64.tar.gz && chmod 700 sfwallhaven
devel-su sh sfwallhaven/install.sh "$PWD/sfwallhaven"
```

`devel-su` asks for your root password. Then open **Wallhaven** from the app grid and choose a schedule.

## How it works (technical)

### All features

- Schedule: off, 30 min, 1/3/6/12 h, or daily.
  - The service checks wall-clock time every minute. Monotonic timers stop during suspend, so a due change runs right after wake-up.
- Search:
  - search words and excluded tags;
  - General/Anime/People categories;
  - sorting (random, toplist with period, most favorited, most viewed, newest);
  - minimum resolution and portrait only;
  - an optional API key for Sketchy/NSFW content.
- Pre-download: keeps 0, 1, 3 or 5 images ready, downloaded on Wi-Fi only, so changes are instant and cost no mobile data. The queue is refilled from scratch when the search settings change.
- Wi-Fi only switch for live downloads.
- History of the last 100 wallpapers. For each: use again, save to Gallery, favorite, block, or open on Wallhaven.
- Favorites: stored locally. "Source: Favorites only" rotates through them without any downloads.
- Blocking: "Never show again" per wallpaper, plus "Unblock all".
- Keep as ambience: keeps the current image as a permanent, favorite ambience.
- Save to Gallery: copies the image to `~/Pictures/Wallhaven`.
- App cover actions: favorite and next.

### Architecture

| Part | Where |
|---|---|
| `daemon/` (Go, static linux/arm64) | `/usr/local/bin/sfwallhaven`, run by the systemd user unit `sfwallhaven.service` (`post-user-session.target`) |
| `app/qml/sfwallhaven.qml` | `/usr/share/sfwallhaven/qml/`, launched with `sailfish-qml sfwallhaven` (not sandboxed) |
| `app/sfwallhaven.desktop`, `app/icon.png` | `/usr/share/applications/`, `/usr/share/sfwallhaven/` |

- **Settings:** dconf `/apps/sfwallhaven/*`, written by the app and read by the service at each change.
- **Status:** dconf `/apps/sfwallhaven/status/*`, written by the service.
- **App to service:** session D-Bus `org.sfwallhaven` at `/org/sfwallhaven`, with methods `Next`, `Keep`, `History`, `Favorites`, `Favorite(id, on)`, `Block(id)`, `UnblockAll`, `Save(id)` and `Use(id)`. An empty id means the current wallpaper.
- **Wallpaper:** set with `com.jolla.ambienced.setAmbience("file://...")`. The previous automatic ambience is removed with `remove(1, contentId)`.
- **Files:** state and images live in `~/.local/share/sfwallhaven/` (`cache/` for ready images, `favorites/`, `kept/`).

### Requirements

Sailfish OS 5.x on aarch64 (uses `com.jolla.ambienced`). Root for the install only; the service runs as your user.

### Build from source

```powershell
cd daemon
$env:CGO_ENABLED='0'; $env:GOOS='linux'; $env:GOARCH='arm64'
go build -trimpath -ldflags '-s -w' -o sfwallhaven .
```

To install your build, put `daemon/sfwallhaven`, `app/qml/sfwallhaven.qml`, `app/icon.png`, `app/sfwallhaven.desktop`, `app/systemd/sfwallhaven.service` and `install.sh` in one folder, `chmod 700` it, copy it to the phone and run `install.sh` on it as above.

## Uninstall

`devel-su sh uninstall.sh` (see the script for what it removes).

## License

MIT, see [LICENSE](LICENSE). Not affiliated with Jolla or Wallhaven.