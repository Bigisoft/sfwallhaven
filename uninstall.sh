#!/bin/sh
# 1. as defaultuser:  systemctl --user disable --now sfwallhaven
# 2. as root (devel-su):
rm -f /usr/local/bin/sfwallhaven /usr/share/applications/sfwallhaven.desktop /usr/lib/systemd/user/sfwallhaven.service
rm -rf /usr/share/sfwallhaven
# 3. optional, as defaultuser: settings, downloaded and kept images
#   dconf reset -f /apps/sfwallhaven/ ; rm -rf ~/.local/share/sfwallhaven
# Pick another ambience in Settings first; kept ambiences can be removed there.
