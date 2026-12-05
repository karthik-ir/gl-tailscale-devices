#!/bin/sh
# Install (or upgrade) ts-devices on the router over SSH.
# Files are copied one by one into existing directories, so no directory
# metadata is touched. An existing /etc/config/ts_devices is never overwritten.
#   usage: tools/install.sh [router]
set -eu
ROUTER=${1:-root@192.168.8.1}
ROOT="$(cd "$(dirname "$0")/.." && pwd)/files"
SSH="ssh -o BatchMode=yes -o ConnectTimeout=5 -o LogLevel=ERROR $ROUTER"

# path:mode, relative to $ROOT. Only files that exist locally are installed.
FILES="usr/bin/ts-devices:0755
etc/init.d/ts-devices:0755
lib/upgrade/keep.d/ts-devices:0644
usr/lib/oui-httpd/rpc/ts-devices:0644
usr/share/oui/menu.d/tsdevices.json:0644
www/views/gl-sdk4-ui-tsdevices.common.js.gz:0644"

RELOAD_NGINX=
for entry in $FILES; do
	f=${entry%%:*}; mode=${entry##*:}
	[ -f "$ROOT/$f" ] || continue
	if [ "$f" = usr/lib/oui-httpd/rpc/ts-devices ]; then
		local_md5=$(md5 -q "$ROOT/$f" 2>/dev/null || md5sum "$ROOT/$f" | cut -d' ' -f1)
		remote_md5=$($SSH "md5sum /$f 2>/dev/null | cut -d' ' -f1" || true)
		# a module that was never there was never cached either
		[ -n "$remote_md5" ] && [ "$remote_md5" != "$local_md5" ] && RELOAD_NGINX=1
	fi
	$SSH "[ -d \"\$(dirname /$f)\" ] || { echo 'missing dir for /$f' >&2; exit 1; }; cat > /$f.ts-new && chmod $mode /$f.ts-new && mv /$f.ts-new /$f" < "$ROOT/$f"
	echo "installed /$f"
done

if $SSH '[ -f /etc/config/ts_devices ]'; then
	echo "kept existing /etc/config/ts_devices"
else
	$SSH 'cat > /etc/config/ts_devices && chmod 0644 /etc/config/ts_devices' < "$ROOT/etc/config/ts_devices"
	echo "installed /etc/config/ts_devices"
fi

if [ -n "$RELOAD_NGINX" ]; then
	# oui-httpd caches RPC modules per worker; graceful reload picks up the new one
	# GL's nginx init has no reload_service; SIGHUP to the master is nginx's
	# own graceful reload (new workers, old ones finish their requests)
	$SSH 'pid=$(ubus call service list "{\"name\":\"nginx\"}" | jsonfilter -e "@.nginx.instances.*.pid" | head -n1); [ -n "$pid" ] && kill -HUP "$pid"' \
		&& echo "reloaded nginx workers (RPC module changed)"
fi

$SSH '/etc/init.d/ts-devices enable && /etc/init.d/ts-devices restart && ts-devices status'
