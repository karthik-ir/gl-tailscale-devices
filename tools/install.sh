#!/bin/sh
# Install (or upgrade) ts-devices on the router over SSH, straight from this
# checkout (development use; the package is the normal way to install).
# The plugin's files are copied one by one, the web pages are put in place for
# every admin UI the router has, and an existing /etc/config/ts_devices is
# never overwritten.
#   usage: tools/install.sh [router]
set -eu
ROUTER=${1:-root@192.168.8.1}
ROOT="$(cd "$(dirname "$0")/.." && pwd)/files"
SSH="ssh -o BatchMode=yes -o ConnectTimeout=5 -o LogLevel=ERROR $ROUTER"

cd "$ROOT"
find . -type f ! -name '.*' | sort | while read -r f; do
	f=${f#./}
	[ "$f" = etc/config/ts_devices ] && continue
	[ -x "$f" ] && mode=0755 || mode=0644
	# new directories are only ever created below the plugin's own /usr/share/ts-devices
	$SSH "case /$f in /usr/share/ts-devices/*) mkdir -p \"\$(dirname /$f)\";; esac; [ -d \"\$(dirname /$f)\" ] || { echo 'missing dir for /$f' >&2; exit 1; }; cat > /$f.ts-new && chmod $mode /$f.ts-new && mv /$f.ts-new /$f" < "$f"
	echo "installed /$f"
done

if $SSH '[ -f /etc/config/ts_devices ]'; then
	echo "kept existing /etc/config/ts_devices"
else
	$SSH 'cat > /etc/config/ts_devices && chmod 0644 /etc/config/ts_devices' < etc/config/ts_devices
	echo "installed /etc/config/ts_devices"
fi

$SSH '/etc/init.d/ts-devices enable && /etc/init.d/ts-devices restart && sh /usr/share/ts-devices/deploy.sh deploy && ts-devices status'
