#!/bin/sh
# One-line installer for ts-devices (Tailscale Devices for GL.iNet and OpenWrt routers).
# Run on the router:
#   curl -fsSL -o /tmp/tsd-install.sh https://github.com/@REPO@/releases/latest/download/install.sh && sh /tmp/tsd-install.sh
#
# Checks the router is supported, downloads the package from the same GitHub
# release as this installer, checks its SHA-256, then installs it with the
# router's package manager: opkg (.ipk) or, from OpenWrt 25.12, apk (.apk).
# Environment (optional):
#   TSD_VERSION=v1.2.3   install that release instead
#   TSD_PKG=/tmp/x.ipk   install a local package file (testing; TSD_IPK also works)
#   TSD_FORCE=1          skip the compatibility check (at your own risk)
set -e
REPO=@REPO@
RELEASE=${TSD_VERSION:-@TAG@}
TSD_PKG=${TSD_PKG:-${TSD_IPK:-}}
if command -v opkg >/dev/null 2>&1; then PM=opkg; NAME=ts-devices.ipk; else PM=apk; NAME=ts-devices.apk; fi
TMP=/tmp/ts-devices-install
CONF=/etc/config/ts_devices

@CHECK@

say() { echo "ts-devices: $*"; }

# curl first: GL firmware ships it, and OpenWrt's wget (uclient-fetch) can
# fail to connect to github.com on some routers where curl works.
fetch() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --retry 2 -m 120 -o "$1" "$2"
	else
		wget -q -T 60 -O "$1" "$2"
	fi
}
die() { echo "ts-devices: error: $*" >&2; rm -rf "$TMP"; exit 1; }

[ "$(id -u)" = 0 ] || die "run this as root on the router"

say "checking this router..."
tsd_check || die "this router is not supported (see above); nothing was changed"

rm -rf "$TMP"
mkdir -p "$TMP"
IPK=$TMP/$NAME

if [ -n "$TSD_PKG" ]; then
	cp "$TSD_PKG" "$IPK" || die "cannot read $TSD_PKG"
	[ -f "$TSD_PKG.sha256" ] && cp "$TSD_PKG.sha256" "$IPK.sha256"
else
	BASE=https://github.com/$REPO/releases/download/$RELEASE
	say "downloading $RELEASE from $BASE"
	fetch "$IPK" "$BASE/$NAME" || die "download failed (does release $RELEASE exist?)"
	fetch "$IPK.sha256" "$BASE/$NAME.sha256" || die "checksum download failed"
fi

if [ -f "$IPK.sha256" ]; then
	want=$(cut -d' ' -f1 < "$IPK.sha256")
	got=$(sha256sum "$IPK" | cut -d' ' -f1)
	[ -n "$want" ] && [ "$want" = "$got" ] || die "checksum mismatch: the download is corrupt or incomplete; try again"
	say "checksum ok"
elif [ -z "$TSD_PKG" ]; then
	die "no checksum to verify against"
fi

if [ $PM = opkg ]; then
	pkg_ver() { tar -xzOf "$1" ./control.tar.gz | tar -xzOf - ./control | sed -n 's/^Version: //p'; }
	have_ver() { opkg status ts-devices | sed -n 's/^Version: //p'; }
	installed() { opkg status ts-devices | grep -q '^Status:.* installed'; }
	pm_install() { opkg install "$1"; }
	REMOVE="opkg remove ts-devices"
else
	pkg_ver() { apk adbdump "$1" 2>/dev/null | sed -n '/^info:/,/^[a-z]/s/^  version: //p' | head -n1; }
	installed() { apk info -e ts-devices >/dev/null 2>&1; }
	have_ver() { installed && apk info ts-devices 2>/dev/null | sed -n '1s/^ts-devices-\(.*\) description:.*$/\1/p'; }
	# the package is not signed by OpenWrt: its SHA-256 was checked above
	pm_install() { apk add --allow-untrusted "$1"; }
	REMOVE="apk del ts-devices"
fi

# An earlier copy installed by tools/install.sh is not known to the package
# manager: keep the user's settings across the switch to the package.
KEEP=
if [ -x /usr/bin/ts-devices ] && ! installed; then
	say "replacing an earlier non-package install (your settings are kept)"
	[ -f "$CONF" ] && cp "$CONF" "$TMP/ts_devices.keep" && KEEP=1
fi

want_ver=$(pkg_ver "$IPK")
[ -n "$want_ver" ] || die "the package file is not a valid ts-devices package"
old_ver=$(have_ver || true)

say "installing $want_ver..."
pm_install "$IPK" || die "$PM could not install the package"

new_ver=$(have_ver || true)
if [ "$new_ver" != "$want_ver" ]; then
	# opkg does not downgrade: it keeps the newer version and returns success
	rm -rf "$TMP"
	die "kept the installed version $new_ver; $PM did not change it to $want_ver (run '$REMOVE' first)"
fi
[ "$old_ver" = "$want_ver" ] && say "version $want_ver was already installed"

if [ -n "$KEEP" ]; then
	cp "$TMP/ts_devices.keep" "$CONF"
	rm -f "$CONF-opkg" "$CONF.apk-new"
	/etc/init.d/ts-devices restart
fi

rm -rf "$TMP"
say "done: version $new_ver installed"
