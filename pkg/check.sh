# Compatibility check, shared by the package's preinst and the one-line
# installer (both are assembled from this file by tools/build-ipk.py).
# Prints one line per problem and returns 1 if the router is unsupported.
# Set TSD_FORCE=1 to install anyway (at your own risk).
tsd_check() {
	_bad=0
	_no() { echo "  - $*"; _bad=1; }

	_glv=$(cat /etc/glversion 2>/dev/null)
	case "$_glv" in
		4.*) ;;
		"") _no "not GL.iNet firmware (/etc/glversion missing)" ;;
		*) _no "GL firmware $_glv is not supported (needs 4.x)" ;;
	esac
	[ -x /sbin/fw4 ] && [ -x /usr/sbin/nft ] ||
		_no "firewall is not fw4/nftables (OpenWrt 22.03 or newer needed)"
	[ -x /usr/sbin/tailscale ] ||
		_no "Tailscale is not installed (set it up in Applications > Tailscale first)"
	[ -d /usr/lib/oui-httpd/rpc ] && [ -d /usr/share/oui/menu.d ] && [ -d /www/views ] ||
		_no "GL's web interface (oui-httpd) was not found"
	_mode=$(uci -q get glconfig.general.mode)
	[ -z "$_mode" ] || [ "$_mode" = router ] ||
		_no "router is in '$_mode' mode; the plugin only works in Router mode"

	if [ "$_bad" = 1 ]; then
		if [ "${TSD_FORCE:-0}" = 1 ]; then
			echo "  (TSD_FORCE=1: continuing anyway)"
			return 0
		fi
		return 1
	fi
	return 0
}
