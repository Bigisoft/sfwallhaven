#!/bin/sh
# Run as root on the phone (devel-su). Argument: staging directory holding
# sfwallhaven, sfwallhaven.qml, icon.png, sfwallhaven.desktop and
# sfwallhaven.service (default /tmp/sfw). It must be a real directory owned
# by defaultuser and not writable by others.
set -e
S=${1:-/tmp/sfw}
if [ -L "$S" ] || [ ! -d "$S" ]; then echo "refusing $S: not a plain directory"; exit 1; fi
if [ "$(stat -c %U "$S")" != defaultuser ] || [ -n "$(find "$S" -maxdepth 0 -perm -o+w)" ]; then
  echo "refusing $S: wrong owner or writable by others"; exit 1
fi
for f in sfwallhaven sfwallhaven.qml icon.png sfwallhaven.desktop sfwallhaven.service; do
  if [ -L "$S/$f" ] || [ ! -f "$S/$f" ]; then echo "refusing $S/$f"; exit 1; fi
done
install -m 755 "$S/sfwallhaven" /usr/local/bin/sfwallhaven
install -d /usr/share/sfwallhaven/qml
install -m 644 "$S/sfwallhaven.qml" /usr/share/sfwallhaven/qml/sfwallhaven.qml
install -m 644 "$S/icon.png" /usr/share/sfwallhaven/icon.png
install -m 644 "$S/sfwallhaven.desktop" /usr/share/applications/sfwallhaven.desktop
install -m 644 "$S/sfwallhaven.service" /usr/lib/systemd/user/sfwallhaven.service
rm -rf "$S"
echo installed
# then, as defaultuser:
#   systemctl --user daemon-reload && systemctl --user restart sfwallhaven
