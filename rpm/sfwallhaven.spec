# Packs a prebuilt static aarch64 binary: no stripping, no debuginfo, no
# automatic dependency scan (the binary is static Go).
%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
%define _binary_payload w6.xzdio
AutoReqProv: no

Name:       sfwallhaven
Version:    %{?ver}%{!?ver:0.0.0}
Release:    1
Summary:    Wallhaven: fresh wallpapers from wallhaven.cc on a schedule
License:    MIT
URL:        https://github.com/Bigisoft/sfwallhaven
Requires:   sailfishsilica-qt5
Requires:   libsailfishapp-launcher
Requires:   dconf
Requires:   systemd
Requires:   python3-base
Requires:   glib2

%description
Wallhaven changes the wallpaper (the ambience) on a schedule with pictures
from wallhaven.cc, downloaded in advance on Wi-Fi. A service in the user
session does the changes; the Silica app sets the schedule and search, and
keeps favorites and history. Made for Jolla phones.

%install
rm -rf %{buildroot}
install -D -m 755 %{_sourcedir}/sfwallhaven %{buildroot}/usr/bin/sfwallhaven
install -D -m 644 %{_sourcedir}/sfwallhaven.service %{buildroot}/usr/lib/systemd/user/sfwallhaven.service
install -d -m 755 %{buildroot}/usr/share/sfwallhaven/qml
install -m 644 %{_sourcedir}/*.qml %{buildroot}/usr/share/sfwallhaven/qml/
install -m 644 %{_sourcedir}/icon.png %{buildroot}/usr/share/sfwallhaven/icon.png
install -D -m 644 %{_sourcedir}/sfwallhaven.desktop %{buildroot}/usr/share/applications/sfwallhaven.desktop
install -D -m 755 %{_sourcedir}/sfupdate-check %{buildroot}/usr/libexec/%{name}/sfupdate-check
install -D -m 644 %{_sourcedir}/%{name}-update.service %{buildroot}/usr/lib/systemd/user/%{name}-update.service
install -D -m 644 %{_sourcedir}/%{name}-update.timer %{buildroot}/usr/lib/systemd/user/%{name}-update.timer
install -D -m 644 %{_sourcedir}/%{name}.repo %{buildroot}/usr/share/sfupdate/repos.d/%{name}

# The service runs in the user session. It is enabled for every user with
# "systemctl --global" (a link in /etc/systemd/user, made at install, not
# shipped in the package), and started or stopped in the running session
# with Sailfish's systemctl-user, the way Jolla's own packages do it.

%pre
# first package install over an older script install: stop it, drop the
# per-user enable link it made and the binary no package owns (settings and
# pictures in the home folder are kept)
if [ "$1" -eq 1 ] && [ -e /usr/local/bin/sfwallhaven ]; then
    if loginctl list-sessions 2>/dev/null | grep -q seat0; then
        systemctl-user disable --now sfwallhaven >/dev/null 2>&1 || :
    fi
    for u in $(getent group users | cut -d: -f4 | tr ',' ' '); do
        h=$(getent passwd "$u" | cut -d: -f6)
        l="$h/.config/systemd/user/post-user-session.target.wants/sfwallhaven.service"
        [ -n "$h" ] && [ -L "$l" ] && rm -f "$l"
    done
    rm -f /usr/local/bin/sfwallhaven
fi
:

%post
# daily update check: enabled for every user, started in the running session
# (it also takes away an update notice right after the update is installed)
systemctl --global enable %{name}-update.timer >/dev/null 2>&1 || :
if loginctl list-sessions 2>/dev/null | grep -q seat0; then
    systemctl-user daemon-reload >/dev/null 2>&1 || :
    systemctl-user start %{name}-update.timer >/dev/null 2>&1 || :
    systemctl-user start --no-block %{name}-update.service >/dev/null 2>&1 || :
fi
if [ "$1" -eq 1 ]; then
    systemctl --global enable sfwallhaven >/dev/null 2>&1 || :
fi
if loginctl list-sessions 2>/dev/null | grep -q seat0; then
    systemctl-user daemon-reload >/dev/null 2>&1 || :
    # restart, not start: makes sure the packaged binary runs even if an
    # old script install's copy could not be stopped in %pre
    [ "$1" -eq 1 ] && { systemctl-user restart sfwallhaven >/dev/null 2>&1 || :; }
fi
:

%preun
if [ "$1" -eq 0 ]; then
    if loginctl list-sessions 2>/dev/null | grep -q seat0; then
        systemctl-user stop %{name}-update.timer %{name}-update.service >/dev/null 2>&1 || :
    fi
    systemctl --global disable %{name}-update.timer >/dev/null 2>&1 || :
fi
if [ "$1" -eq 0 ]; then
    if loginctl list-sessions 2>/dev/null | grep -q seat0; then
        systemctl-user stop sfwallhaven >/dev/null 2>&1 || :
    fi
    systemctl --global disable sfwallhaven >/dev/null 2>&1 || :
fi
:

%postun
if loginctl list-sessions 2>/dev/null | grep -q seat0; then
    systemctl-user daemon-reload >/dev/null 2>&1 || :
    [ "$1" -ge 1 ] && { systemctl-user try-restart sfwallhaven >/dev/null 2>&1 || :; }
fi
:

%files
%dir /usr/libexec/%{name}
/usr/libexec/%{name}/sfupdate-check
/usr/lib/systemd/user/%{name}-update.service
/usr/lib/systemd/user/%{name}-update.timer
%dir /usr/share/sfupdate
%dir /usr/share/sfupdate/repos.d
/usr/share/sfupdate/repos.d/%{name}
%defattr(-,root,root,-)
/usr/bin/sfwallhaven
/usr/lib/systemd/user/sfwallhaven.service
/usr/share/sfwallhaven
/usr/share/applications/sfwallhaven.desktop
