# Compatibility check, shared by the package's preinst and the one-line
# installer (both are assembled from this file by tools/build-ipk.py and
# tools/build-apk.sh).
# Prints one line per problem and returns 1 if the router is unsupported.
# Set TSD_FORCE=1 to install anyway (at your own risk).
tsd_check() {
	_bad=0
	_no() { echo "  - $*"; _bad=1; }
	if command -v apk >/dev/null 2>&1; then _add="apk add"; else _add="opkg install"; fi

	[ -x /sbin/fw4 ] && [ -x /usr/sbin/nft ] ||
		_no "firewall is not fw4/nftables (OpenWrt 22.03 or newer needed)"

	if [ -f /etc/glversion ]; then
		# GL.iNet firmware: Tailscale and the web pages come from GL
		_glv=$(cat /etc/glversion)
		case "$_glv" in
			4.*) ;;
			*) _no "GL firmware $_glv is not supported (needs 4.x)" ;;
		esac
		[ -x /usr/sbin/tailscale ] ||
			_no "Tailscale is not installed (set it up in Applications > Tailscale first)"
		[ -d /usr/lib/oui-httpd/rpc ] && [ -d /usr/share/oui/menu.d ] && [ -d /www/views ] ||
			_no "GL's web interface (oui-httpd) was not found"
		_mode=$(uci -q get glconfig.general.mode)
		[ -z "$_mode" ] || [ "$_mode" = router ] ||
			_no "router is in '$_mode' mode; the plugin only works in Router mode"
	else
		# plain OpenWrt (experimental)
		[ -f /etc/openwrt_release ] || _no "this is not OpenWrt (/etc/openwrt_release missing)"
		command -v tailscale >/dev/null 2>&1 ||
			_no "Tailscale is not installed (install it with: $_add tailscale)"
		# busybox's ip cannot make the routing rules the plugin needs
		ip -V 2>&1 | grep -q iproute2 ||
			_no "the full ip command is missing (install it with: $_add ip-full)"
	fi

	if [ "$_bad" = 1 ]; then
		if [ "${TSD_FORCE:-0}" = 1 ]; then
			echo "  (TSD_FORCE=1: continuing anyway)"
			return 0
		fi
		return 1
	fi
	return 0
}
