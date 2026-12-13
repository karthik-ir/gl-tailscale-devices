#!/bin/sh
# Test ts-devices on stock OpenWrt in Docker: no router needed.
#
# Two containers on a private Docker network:
#   tsd-owrt    OpenWrt (official openwrt/rootfs image) acting as the router.
#               eth0 = WAN (Docker's default network), eth1 = LAN (br-lan).
#               LuCI is published on http://127.0.0.1:8081 (user root, no password).
#   tsd-client  a small Alpine container on the LAN, routed through tsd-owrt,
#               so its traffic really passes the plugin's rules.
# A dummy "tailscale0" interface with Tailscale's own table 52 and rule 5270
# stands in for a Tailscale exit node: traffic sent there is counted and dropped.
#
#   tools/openwrt-docker.sh up [version]   start OpenWrt (default 24.10.8) and the client
#   tools/openwrt-docker.sh install        build the package from this checkout and install it
#   tools/openwrt-docker.sh test           engine tests plus a real routing test
#   tools/openwrt-docker.sh shell          a shell on the OpenWrt container
#   tools/openwrt-docker.sh down           remove the containers and the network
#
# Everything stays inside the containers; nothing on this machine or on any
# router is changed. Needs Docker and Python 3.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
R=tsd-owrt
C=tsd-client
NET=tsd-lan
# Docker drops replies from addresses it did not assign, so the LAN keeps eth1's own
LAN_IP=10.99.0.2
CLIENT_IP=10.99.0.51
CLIENT_MAC=02:42:aa:00:00:51
PORT=8081

ow() { docker exec -i "$R" sh -c "$1"; }
cl() { docker exec -i "$C" sh -c "$1"; }
say() { printf '\n== %s\n' "$*"; }

# The official images name their platform after OpenWrt's architecture
# (aarch64_generic, x86_64), which Docker does not match, so pull by digest.
pull() {
	case "$(uname -m)" in
		arm64|aarch64) target=armsr-armv8 ;;
		x86_64|amd64) target=x86-64 ;;
		*) echo "unsupported machine $(uname -m)" >&2; exit 1 ;;
	esac
	tag="openwrt/rootfs:$target-v$1"
	# 24.10 tags are image lists, 25.12 tags a single image
	ref=$(docker manifest inspect "$tag" | python3 -c '
import json, sys
m = json.load(sys.stdin).get("manifests")
print("@" + next(x["digest"] for x in m if x["platform"]["architecture"] != "unknown") if m else "")')
	[ -n "$ref" ] && ref="openwrt/rootfs$ref" || ref=$tag
	docker pull -q "$ref" >/dev/null
	docker tag "$ref" "tsd/openwrt:$1"
}

cmd_up() {
	version=${1:-24.10.8}
	say "OpenWrt $version"
	pull "$version"
	docker network inspect "$NET" >/dev/null 2>&1 ||
		docker network create --subnet 10.99.0.0/24 --gateway 10.99.0.254 "$NET" >/dev/null
	docker rm -f "$R" "$C" >/dev/null 2>&1 || true
	docker create --name "$R" --hostname openwrt --cap-add NET_ADMIN \
		-p "127.0.0.1:$PORT:80" "tsd/openwrt:$version" /sbin/init >/dev/null
	docker network connect --ip 10.99.0.2 "$NET" "$R"
	docker start "$R" >/dev/null
	sleep 6

	# WAN: the address Docker gave eth0. LAN: br-lan on eth1 only.
	wan=$(docker inspect "$R" --format '{{(index .NetworkSettings.Networks "bridge").IPAddress}}')
	gw=$(docker inspect "$R" --format '{{(index .NetworkSettings.Networks "bridge").Gateway}}')
	ow "
		br=\$(uci show network | grep \"name='br-lan'\" | cut -d. -f2)
		uci -q delete network.\$br.ports; uci add_list network.\$br.ports=eth1
		uci set network.lan.ipaddr=$LAN_IP; uci set network.lan.netmask=255.255.255.0
		uci -q delete network.wan; uci -q delete network.wan6
		uci set network.wan=interface; uci set network.wan.device=eth0; uci set network.wan.proto=static
		uci set network.wan.ipaddr=$wan; uci set network.wan.netmask=255.255.0.0
		uci set network.wan.gateway=$gw; uci add_list network.wan.dns=1.1.1.1
		uci commit network; /etc/init.d/network restart"
	sleep 5
	# Docker publishes LuCI's port on the WAN side, which the firewall closes
	ow 'uci set firewall.tsd_test_luci=rule; uci set firewall.tsd_test_luci.name=tsd-test-luci
		uci set firewall.tsd_test_luci.src=wan; uci set firewall.tsd_test_luci.proto=tcp
		uci set firewall.tsd_test_luci.dest_port=80; uci set firewall.tsd_test_luci.target=ACCEPT
		uci commit firewall; /etc/init.d/firewall reload' >/dev/null 2>&1
	ow 'wget -q -O /dev/null https://downloads.openwrt.org/' || { echo "OpenWrt has no internet" >&2; exit 1; }

	say "Tailscale, ip-full and conntrack from OpenWrt's feed"
	if ow 'command -v opkg' >/dev/null; then
		ow 'opkg update >/dev/null && opkg install tailscale ip-full conntrack >/dev/null'
	else
		ow 'apk update >/dev/null && apk add tailscale ip-full conntrack >/dev/null'
	fi
	# no tun device and no tailnet in a container: stop tailscaled and fake its routing
	ow '/etc/init.d/tailscale stop; /etc/init.d/tailscale disable' >/dev/null 2>&1 || true
	fake_tailscale

	say "LAN client $CLIENT_IP ($CLIENT_MAC)"
	docker run -d --name "$C" --network "$NET" --ip "$CLIENT_IP" --mac-address "$CLIENT_MAC" \
		--cap-add NET_ADMIN alpine sleep infinity >/dev/null
	cl "ip route replace default via $LAN_IP"
	echo "ready: LuCI on http://127.0.0.1:$PORT (root, no password)"
}

cmd_install() {
	say "build and install the package"
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	if ow 'command -v opkg' >/dev/null; then
		python3 "$ROOT/tools/build-ipk.py" 0.0.0-docker >/dev/null
		for f in ts-devices.ipk ts-devices.ipk.sha256 install.sh; do docker cp "$ROOT/dist/$f" "$R:/tmp/$f"; done
		ow 'TSD_FORCE=1 TSD_IPK=/tmp/ts-devices.ipk sh /tmp/install.sh 2>&1 | grep -v -e ^Updating -e ^Database'
	else
		# apk-based OpenWrt (25.12+): no .apk build yet, copy the files instead
		COPYFILE_DISABLE=1 tar -C "$ROOT/files" -cf "$tmp/files.tar" .
		docker cp "$tmp/files.tar" "$R:/tmp/files.tar"
		ow 'cd / && tar -xf /tmp/files.tar && rm /tmp/files.tar &&
			/etc/init.d/ts-devices enable && /etc/init.d/ts-devices restart &&
			sh /usr/share/ts-devices/deploy.sh deploy'
	fi
}

# Tailscale's routing for an exit node, faked as tailscaled sets it up: table 52
# with a default route to a dummy tailscale0, "throw" routes for the router's
# own networks (so its replies to them use the normal tables), and rule 5270.
# A network restart removes the rule (tailscaled would add it back), so this
# runs again before tests.
# A test-only nft table counts the client's forwarded packets per way out,
# ahead of the firewall.
fake_tailscale() {
	ow "ip link show tailscale0 >/dev/null 2>&1 || { ip link add tailscale0 type dummy && ip link set tailscale0 up; }
		ip route replace default dev tailscale0 table 52
		for n in 127.0.0.0/8 10.99.0.0/24 \$(ip -4 route show dev eth0 scope link | cut -d' ' -f1); do
			ip route replace throw \$n table 52
		done
		ip rule show pref 5270 | grep -q . || ip rule add pref 5270 lookup 52
		nft list table inet tsd_test >/dev/null 2>&1 || nft -f - <<EOF
table inet tsd_test {
	chain count {
		type filter hook forward priority filter - 10; policy accept;
		ip saddr $CLIENT_IP oifname \"tailscale0\" counter
		ip saddr $CLIENT_IP oifname \"eth0\" counter
	}
}
EOF"
}

# packets the client has sent out through tailscale0 and through the WAN so far
counts() {
	ow 'nft list chain inet tsd_test count' | awk '/oifname "tailscale0"/{for(i=1;i<=NF;i++) if($i=="packets") t=$(i+1)}
		/oifname "eth0"/{for(i=1;i<=NF;i++) if($i=="packets") w=$(i+1)} END{print t+0, w+0}'
}

# Where does the client's traffic go now, and does the internet answer?
#   -> "wan, answered" | "tailscale0, no answer" (the dummy drops it) | ...
probe() {
	set -- $(counts)
	if cl 'ping -c2 -W2 1.1.1.1 >/dev/null 2>&1'; then a=answered; else a="no answer"; fi
	set -- "$@" $(counts)
	if [ "$3" -gt "$1" ] && [ "$4" -eq "$2" ]; then via=tailscale0
	elif [ "$4" -gt "$2" ] && [ "$3" -eq "$1" ]; then via=wan
	else via="both or neither ($1>$3 ts, $2>$4 wan)"; fi
	echo "$via, $a"
}

cmd_test() {
	say "engine tests"
	TSD_RUN="docker exec -i $R sh -c" "$ROOT/tools/test-engine.sh" || true

	say "routing: does the client's traffic go where its switch says?"
	fake_tailscale
	fail=0
	expect() { # expect <policy> <result>
		ow "ts-devices -q set $CLIENT_MAC $1"
		got=$(probe)
		if [ "$got" = "$2" ]; then echo "  ok    $1 -> $got"; else echo "  FAIL  $1 -> $got (wanted $2)"; fail=1; fi
	}
	expect direct "wan, answered"
	expect tailscale "tailscale0, no answer"
	expect direct "wan, answered"
	ow "ts-devices -q set $CLIENT_MAC default"
	[ $fail = 0 ] && echo "routing tests passed" || { echo "routing tests FAILED"; exit 1; }
}

cmd_down() {
	docker rm -f "$R" "$C" >/dev/null 2>&1 || true
	docker network rm "$NET" >/dev/null 2>&1 || true
	echo "removed"
}

case "${1:-}" in
	up) shift; cmd_up "$@" ;;
	install) cmd_install ;;
	test) cmd_test ;;
	shell) docker exec -it "$R" /bin/ash ;;
	down) cmd_down ;;
	*) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
