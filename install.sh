#!/bin/sh
# Run as root on the phone (devel-su). Argument: staging directory holding
# sfwallhaven, sfwallhaven.qml, icon.png, sfwallhaven.desktop and
# sfwallhaven.service (default /tmp/sfw), owned by defaultuser or root and
# not writable by group or others. The files are first copied (without
# following symlinks) into a root-only directory, checked there, and
# installed only from that copy.
set -e
S=${1:-/tmp/sfw}
FILES="sfwallhaven sfwallhaven.qml icon.png sfwallhaven.desktop sfwallhaven.service"
owner_ok() { o=$(stat -c %U "$1"); [ "$o" = defaultuser ] || [ "$o" = root ]; }
no_gw() { [ $(( 0$(stat -c %a "$1") & 022 )) -eq 0 ]; }
if [ -L "$S" ] || [ ! -d "$S" ] || ! owner_ok "$S" || ! no_gw "$S"; then
  echo "refusing $S: not a private directory"; exit 1
fi
P=$(mktemp -d /root/sfw.XXXXXX)
trap 'rm -rf "$P"' EXIT
chmod 700 "$P"
for f in $FILES; do
  cp -P "$S/$f" "$P/$f"
  if [ -L "$P/$f" ] || [ ! -f "$P/$f" ]; then echo "refusing $S/$f: not a regular file"; exit 1; fi
done
install -m 755 "$P/sfwallhaven" /usr/local/bin/sfwallhaven
install -d /usr/share/sfwallhaven/qml
install -m 644 "$P/sfwallhaven.qml" /usr/share/sfwallhaven/qml/sfwallhaven.qml
install -m 644 "$P/icon.png" /usr/share/sfwallhaven/icon.png
install -m 644 "$P/sfwallhaven.desktop" /usr/share/applications/sfwallhaven.desktop
install -m 644 "$P/sfwallhaven.service" /usr/lib/systemd/user/sfwallhaven.service
rm -rf "$S"
su defaultuser -s /bin/sh -c 'export XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket; systemctl --user daemon-reload; systemctl --user enable --now sfwallhaven' >/dev/null 2>&1 || echo "start it as your user: systemctl --user enable --now sfwallhaven"
echo installed
# then, as defaultuser:
#   systemctl --user daemon-reload && systemctl --user restart sfwallhaven
