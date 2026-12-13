#!/bin/sh
# Build ts-devices.apk for OpenWrt 25.12 and newer (apk-tools 3) into dist/.
#
#   tools/build-apk.sh <version> [owner/repo]
#
# Same files and package scripts as the .ipk (tools/build-ipk.py). OpenWrt's
# own apk cannot make packages, so this uses `apk mkpkg` from Alpine's
# apk-tools 3 in a throwaway Docker container. Needs Docker.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Alpine 3.23 (apk-tools 3.0.9), pinned
IMAGE=alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2
EXECUTABLE="usr/bin/ts-devices etc/init.d/ts-devices usr/share/ts-devices/deploy.sh"

VERSION=${1:?usage: tools/build-apk.sh <version> [owner/repo]}
REPO=${2:-${GITHUB_REPOSITORY:-karthik-ir/gl-tailscale-devices}}
VERSION=${VERSION#v}
# apk versions look like 1.2.3[_suffix]-rN; OpenWrt packages carry a release
case "$VERSION" in *-r[0-9]*) ;; *) VERSION=$VERSION-r1 ;; esac
case "$VERSION" in
	[0-9]*) ;;
	*) echo "bad version: $VERSION" >&2; exit 1 ;;
esac

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir "$W/root" "$W/scripts"

# the files, without macOS metadata or dotfiles
(cd "$ROOT/files" && COPYFILE_DISABLE=1 tar -cf - --exclude '.*' -- *) | tar -xf - -C "$W/root"
find "$W/root" -type d -exec chmod 755 {} +
find "$W/root" -type f -exec chmod 644 {} +
for f in $EXECUTABLE; do chmod 755 "$W/root/$f"; done

# package scripts, with the compatibility check filled in
for s in preinst postinst prerm postrm; do
	awk -v check="$ROOT/pkg/check.sh" '
		$0 == "@CHECK@" { while ((getline l < check) > 0) print l; next } { print }' \
		"$ROOT/pkg/$s" > "$W/scripts/$s"
	chmod 755 "$W/scripts/$s"
done

# Inside the container: copy the tree so it is owned by root, whoever owns
# the checkout, then pack it. apk runs the *-upgrade scripts instead of the
# install ones on upgrade, and no deinstall scripts on upgrade.
docker run --rm -v "$W:/w" "$IMAGE" sh -euc '
	cp -a /w/root /tmp/root && chown -R 0:0 /tmp/root
	apk mkpkg \
		--info "name:ts-devices" \
		--info "version:$1" \
		--info "arch:noarch" \
		--info "license:MIT" \
		--info "origin:ts-devices" \
		--info "url:https://github.com/$2" \
		--info "maintainer:${2%%/*}" \
		--info "description:Per-device Tailscale exit node switch for OpenWrt and GL.iNet routers" \
		--files /tmp/root \
		--script pre-install:/w/scripts/preinst \
		--script pre-upgrade:/w/scripts/preinst \
		--script post-install:/w/scripts/postinst \
		--script post-upgrade:/w/scripts/postinst \
		--script pre-deinstall:/w/scripts/prerm \
		--script post-deinstall:/w/scripts/postrm \
		--output /w/ts-devices.apk
	chown "$3" /w/ts-devices.apk' sh "$VERSION" "$REPO" "$(id -u):$(id -g)"

mkdir -p "$ROOT/dist"
cp "$W/ts-devices.apk" "$ROOT/dist/ts-devices.apk"
cd "$ROOT/dist"
if command -v sha256sum >/dev/null; then sha256sum ts-devices.apk > ts-devices.apk.sha256
else shasum -a 256 ts-devices.apk > ts-devices.apk.sha256; fi
echo "built dist/ts-devices.apk ($(wc -c < ts-devices.apk | tr -d ' ') bytes), version $VERSION"
