#!/bin/sh
# Run as root on the phone (devel-su), with the files copied to /tmp/sfw/.
set -e
S=/tmp/sfw
install -m 755 $S/sfwallhaven /usr/local/bin/sfwallhaven
install -d /usr/share/sfwallhaven/qml
install -m 644 $S/sfwallhaven.qml /usr/share/sfwallhaven/qml/sfwallhaven.qml
install -m 644 $S/icon.png /usr/share/sfwallhaven/icon.png
install -m 644 $S/sfwallhaven.desktop /usr/share/applications/sfwallhaven.desktop
install -m 644 $S/sfwallhaven.service /usr/lib/systemd/user/sfwallhaven.service
rm -rf $S
echo installed
# then, as defaultuser:
#   systemctl --user daemon-reload && systemctl --user enable --now sfwallhaven
