# sfwallhaven

Rotating [Wallhaven](https://wallhaven.cc) wallpapers for Sailfish OS. A background service changes the ambience, which is the home and lock screen image, on a schedule. A Silica app ("Wallhaven" in the app grid) holds the settings, history and favorites.

Tested on a Jolla Phone (2026), Sailfish OS 5.2.0.23, aarch64, screen 1032x2272.

## Features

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

## How it works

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

## Build

```powershell
cd daemon
$env:CGO_ENABLED='0'; $env:GOOS='linux'; $env:GOARCH='arm64'
go build -trimpath -ldflags '-s -w' -o sfwallhaven .
```

## Install

Copy `daemon/sfwallhaven`, `app/qml/sfwallhaven.qml`, `app/icon.png`, `app/sfwallhaven.desktop` and `app/systemd/sfwallhaven.service` to `/tmp/sfw/` on the phone. Then:

```sh
devel-su -c /path/to/install.sh
systemctl --user daemon-reload && systemctl --user enable --now sfwallhaven
```

See `uninstall.sh` to remove it.
