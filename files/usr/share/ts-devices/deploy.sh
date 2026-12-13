#!/bin/sh
# Put the plugin's web pages in place for every admin UI found on this router.
#
# The package keeps each UI under /usr/share/ts-devices/ui. This copies the
# parts for the UIs that exist (GL's admin panel, LuCI) to where they look for
# them and asks them to notice. It only writes and removes this plugin's files.
#
#   deploy.sh deploy | undeploy
STAGE=/usr/share/ts-devices/ui

# source (under $STAGE), target, mode
GL_MAP="gl/rpc.lua /usr/lib/oui-httpd/rpc/ts-devices 0644
gl/menu.json /usr/share/oui/menu.d/tsdevices.json 0644
gl/view.js.gz /www/views/gl-sdk4-ui-tsdevices.common.js.gz 0644"
LUCI_MAP="luci/rpcd.sh /usr/libexec/rpcd/ts-devices 0755
luci/acl.json /usr/share/rpcd/acl.d/luci-app-ts-devices.json 0644
luci/menu.json /usr/share/luci/menu.d/luci-app-ts-devices.json 0644
luci/view.js /www/luci-static/resources/view/ts-devices/devices.js 0644"
LUCI_VIEW_DIR=/www/luci-static/resources/view/ts-devices
# rpcd's plugin directory only exists once some package puts a plugin there
# (stock OpenWrt has none); remember if we made it, to remove it again
RPCD_DIR=/usr/libexec/rpcd
MADE_RPCD_DIR=/usr/share/ts-devices/made-rpcd-dir

has_gl() { [ -d /usr/lib/oui-httpd/rpc ] && [ -d /usr/share/oui/menu.d ] && [ -d /www/views ]; }
has_luci() { [ -d /usr/share/luci/menu.d ] && [ -d /www/luci-static/resources/view ] &&
	[ -x /sbin/rpcd ] && [ -d /usr/share/rpcd/acl.d ]; }

# copy through a temporary name so a page is never half written
put() { mkdir -p "$(dirname "$2")" && cp "$STAGE/$1" "$2.ts-new" && chmod "$3" "$2.ts-new" && mv "$2.ts-new" "$2"; }
drop() { rm -f "$2"; }
each() { echo "$1" | while read -r s t m; do "$2" "$s" "$t" "$m" || exit 1; done; }

# GL's web server caches RPC modules per worker; its init script has no reload,
# so SIGHUP the master (nginx's own graceful reload).
reload_gl() {
	pid=$(ubus call service list '{"name":"nginx"}' 2>/dev/null | jsonfilter -e '@.nginx.instances.*.pid' | head -n1)
	[ -n "$pid" ] && kill -HUP "$pid"
}
# LuCI caches its menu; rpcd reads its plugins and access lists again on SIGHUP
# (what every LuCI package does when it installs).
reload_luci() {
	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache
	pid=$(pidof rpcd) && kill -HUP $pid
}

case "$1" in
	deploy)
		hosts=
		if has_gl; then each "$GL_MAP" put && reload_gl && hosts="$hosts GL"; fi
		if has_luci; then
			[ -d $RPCD_DIR ] || { mkdir -p $RPCD_DIR && : > $MADE_RPCD_DIR; }
			each "$LUCI_MAP" put && reload_luci && hosts="$hosts LuCI"
		fi
		echo "ts-devices: pages installed for:${hosts:- no admin UI found}"
		;;
	undeploy)
		each "$GL_MAP" drop
		each "$LUCI_MAP" drop
		rmdir $LUCI_VIEW_DIR 2>/dev/null
		[ -f $MADE_RPCD_DIR ] && rmdir $RPCD_DIR 2>/dev/null
		rm -f $MADE_RPCD_DIR
		reload_gl
		reload_luci
		;;
	*) echo "usage: deploy.sh deploy|undeploy" >&2; exit 1 ;;
esac
exit 0
