# sfwallhaven - fresh wallpapers from Wallhaven, automatically

**Made for Jolla phones running Sailfish OS.** Tested on the Jolla Phone (2026) with Sailfish OS 5.2.

## What it does for you

sfwallhaven changes your phone's wallpaper (the home and lock screen picture, called the ambience on Sailfish) on a schedule, using pictures from [Wallhaven](https://wallhaven.cc), a large community wallpaper site.

- Pick how often: every 30 minutes, every few hours, or once a day at a time you choose.
- Pick what you like: search words, categories, sorting such as random or most popular, and portrait pictures that fit the phone.
- It downloads the next pictures in advance on Wi-Fi, so changes are instant and use no mobile data.
- Keep the ones you love: favorite them, save them to your Gallery, or keep one as a permanent ambience.
- Browse small previews and choose the next wallpaper yourself, or leave out pictures with certain tags.
- Never see a picture again with one tap, and browse your last 100 wallpapers.

Everything is set in the **Wallhaven** app in your app grid. By default only safe-for-work pictures are used; mature content needs your own Wallhaven API key.

<img src="docs/first-page.jpg" width="160" alt="First page (wallpaper blurred)">
<img src="docs/browse.jpg" width="160" alt="Browse (wallpapers blurred)">
<img src="docs/wallpaper.jpg" width="160" alt="A wallpaper with its tags (blurred)">
<img src="docs/pictures.jpg" width="160" alt="Which pictures to take, with the tags left out">
<img src="docs/history.jpg" width="160" alt="History (wallpapers blurred)">

## Install

1. On your Jolla phone, allow apps from outside the Jolla Store: **Settings > Security > Untrusted software** and turn it on.
2. Download the latest **sfwallhaven-...aarch64.rpm** from the [Releases page](https://github.com/Bigisoft/sfwallhaven/releases/latest) on the phone.
3. Tap the downloaded file (in the browser's downloads or the File Manager) and confirm **Install**.

Then open **Wallhaven** from the app grid and choose a schedule.

**Updating:** download the newer RPM from the Releases page and tap it; your settings, favorites and history are kept.

## How it works (technical)

### All features

- Schedule: off, 30 min, 1/3/6/12 h, or daily at a chosen time (dconf `dailytime`, `HH:MM`, default `00:00`). The service ticks at the start of every clock minute, so a daily change runs on its minute; if the phone was asleep or off then, it runs once at the first tick after it wakes. The interval schedules count from the last change.
  - The service checks wall-clock time every minute. Monotonic timers stop during suspend, so a due change runs right after wake-up.
- Search:
  - search words and excluded tags;
  - General/Anime/People categories;
  - sorting (random, toplist with period, most favorited, most viewed, newest);
  - minimum resolution and portrait only;
  - an optional API key for Sketchy/NSFW content.
- Pre-download: keeps 0, 1, 3 or 5 images ready, downloaded on Wi-Fi only, so changes are instant and cost no mobile data. The queue is refilled from scratch when the search settings change.
- Browse: pages of previews that match the search settings, loaded as you scroll. Tap one to see it larger with its tags (in the colours of Wallhaven: green, yellow for sketchy, red for NSFW), use it, add it to the favorites or never see it again. Tap a tag to leave out wallpapers that have it; Pictures lists the tags that are left out, a tap allows one again. The current wallpaper and those in History and Favorites open the same way. The first page is loaded ahead on Wi-Fi (unless pre-download is off), and the full picture of a wallpaper you open is loaded on Wi-Fi only.
- Wi-Fi only switch for live downloads and new previews.
- Saved previews: Browse, History and Favorites show small pictures kept on the phone, at most 20 MB besides those of the history and the favorites.
- History of the last 100 wallpapers. For each: use again, save to Gallery, favorite, block, or open on Wallhaven.
- Favorites: stored locally. "Source: Favorites only" rotates through them without any downloads.
- Blocking: "Never show again" per wallpaper. Settings > Blocked wallpapers lists them with previews, to unblock single ones or all.
- Keep as ambience: keeps the current image as a permanent, favorite ambience.
- Save to Gallery: copies the image to `~/Pictures/Wallhaven`.
- App cover actions: favorite and next.

### Architecture

| Part | Where |
|---|---|
| `daemon/` (Go, static linux/arm64) | `/usr/bin/sfwallhaven`, run by the systemd user unit `/usr/lib/systemd/user/sfwallhaven.service` (`post-user-session.target`) |
| `app/qml/` | `/usr/share/sfwallhaven/qml/`, launched with `sailfish-qml sfwallhaven` (not sandboxed) |
| `app/sfwallhaven.desktop`, `app/icon.png` | `/usr/share/applications/`, `/usr/share/sfwallhaven/` |

- **Settings:** dconf `/apps/sfwallhaven/*`, written by the app and read by the service at each change.
- **Status:** dconf `/apps/sfwallhaven/status/*`, written by the service.
- **App to service:** session D-Bus `org.sfwallhaven` at `/org/sfwallhaven`, with methods `Next`, `Keep`, `History`, `Favorites`, `Favorite(id, on)`, `Block(id)`, `Blocked`, `Unblock(id)`, `UnblockAll`, `Save(id)`, `Use(id)`, `Browse(page, seed)`, `Preview(id)`, `Tags(id)` and `Open(id)`. For the methods up to `Save`, an empty id means the current wallpaper.
- **Wallpaper:** set with `com.jolla.ambienced.setAmbience("file://...")`. The previous automatic ambience is removed with `remove(1, contentId)`.
- **Files:** state and images live in `~/.local/share/sfwallhaven/` (`cache/` for ready images, `previews/` for small ones and the tags, `browse.json` for the first page of Browse, `favorites/`, `kept/`).

### Requirements

Sailfish OS 5.x on aarch64 (uses `com.jolla.ambienced`). Untrusted software allowed for the install; Developer mode is not needed. The service runs as your user.

### Packaging and building from source

Wallhaven is an RPM (`rpm/sfwallhaven.spec`) built by GitHub Actions (`.github/workflows/rpm.yml`): a pushed version tag cross-compiles the service in `daemon/` (`CGO_ENABLED=0 GOOS=linux GOARCH=arm64`) and runs `rpmbuild --target aarch64` on Ubuntu, then attaches the RPM to the release. The package installs `/usr/bin/sfwallhaven`, the user unit `/usr/lib/systemd/user/sfwallhaven.service`, the app under `/usr/share/sfwallhaven` and its desktop file. At install the unit is enabled for every user with `systemctl --global enable` (a link in `/etc/systemd/user`) and started in the running session with `systemctl-user`; removal stops and disables it the same way. Installing it over an older script install stops the old service, removes `/usr/local/bin/sfwallhaven` and the old per-user enable link, and keeps your settings and pictures.

To build locally on Linux, install `rpm` and Go, then follow the steps in the workflow file.

## Update notices

Once a day the phone asks GitHub whether a newer version of this add-on is out. If there is one, you get a notification and a line at the top of the app; tap it to open the download page, then install the new RPM as before. Nothing is downloaded or installed on its own, and the notice goes away once the update is installed. Turn it off with the **Check for updates** switch at the bottom of the app, or in a terminal on the phone with `dconf write /apps/sfupdate/enabled false` (this turns it off for all add-ons from the same author; `dconf reset /apps/sfupdate/enabled` turns it back on).

Technical: the user timer `sfwallhaven-update.timer` (enabled for all users with `systemctl --global enable`, runs 10 minutes after the session starts and then hourly) runs `/usr/libexec/sfwallhaven/sfupdate-check`. Each add-on registers itself in `/usr/share/sfupdate/repos.d/sfwallhaven` and ships its own copy of the script; the first run of a day checks every registered add-on in one go (`https://api.github.com/repos/<repo>/releases/latest`, no account or token, so only public repositories), the others find it done (state and lock in `~/.cache/sfupdate`). A newer version is kept in dconf `/apps/sfupdate/available/<package>` for the apps and announced once per version with a notification whose tap action opens the release page in the browser. On every run, and right after an install, notices for versions now installed are withdrawn.

## Something went wrong?

Commands below go in the **Terminal** app (turn on **Settings > Developer tools** first); `devel-su` asks for the developer password you set there. Removing the add-on (see Uninstall) always puts the phone back the way it was.

- **The wallpaper stopped changing**: open the app and check the message under the picture (no network, Wi-Fi only, or an API key problem). Restarting the service helps if it is stuck: `systemctl --user restart sfwallhaven` (as your normal user, no `devel-su`).
- **You want your own wallpaper back**: pick any other ambience in **Settings**, and set the schedule to **Off (manual only)** in the app.

## Uninstall

Pick another ambience in **Settings** first if you like (kept Wallhaven ambiences can be removed there). Then long-press **Wallhaven** in the app grid and tap the **X**, or in the Terminal: `devel-su pkcon remove sfwallhaven`. This stops the service and removes the app.

Your settings, favorites and downloaded pictures stay in your home folder. To remove them too, run as your normal user (not root):

```sh
dconf reset -f /apps/sfwallhaven/
rm -rf ~/.local/share/sfwallhaven
```

## License

MIT, see [LICENSE](LICENSE). Not affiliated with Jolla or Wallhaven.