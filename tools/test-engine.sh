#!/bin/sh
# Test the installed engine on the router. Read-only: it never changes any
# configuration. Fake `tailscale` and `uci` binaries on a temporary PATH
# stand in for the different exit-node states.
#   usage: tools/test-engine.sh [router]      (needs jq on this machine)
#   TSD_RUN="docker exec -i tsd-owrt sh -c" tools/test-engine.sh   (a container instead)
set -u
ROUTER=${1:-root@192.168.8.1}
command -v jq >/dev/null || { echo "jq is needed on this machine" >&2; exit 2; }
# how to run a command string on the router
RUN=${TSD_RUN:-ssh -o BatchMode=yes -o ConnectTimeout=5 -o LogLevel=ERROR $ROUTER}
r() { $RUN "$@"; }
FAIL=0
check() { # check <name> <command that succeeds when the test passes>
	if sh -c "$2" >/dev/null 2>&1; then echo "  ok    $1"; else echo "  FAIL  $1"; FAIL=1; fi
}

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
S=$WORK/status.json
D=$WORK/devices.json

echo "status --json"
r 'ts-devices status --json' > "$S"
check "is valid JSON" "jq -e . '$S'"
check "has the settings and health fields" "jq -e '(.enabled|type==\"boolean\") and (.default_policy|type==\"string\") and (.healthy|type==\"boolean\") and (.warnings|type==\"array\") and (.health.rules|type==\"array\") and (.health.exit_node.state|type==\"string\")' '$S'"
check "says which firmware and the firewall check" "jq -e '(.host==\"gl\" or .host==\"openwrt\") and (.health.firewall_ok|type==\"boolean\") and (.health.exit_node.where|type==\"string\")' '$S'"

echo "devices --json"
r 'ts-devices devices --json' > "$D"
check "is valid JSON" "jq -e . '$D'"
check "every device has the expected fields" "jq -e '.devices|all(.mac|test(\"^([0-9A-F]{2}:){5}[0-9A-F]{2}\$\"))' '$D'"
check "policies are tailscale or direct" "jq -e '.devices|all(.policy==\"tailscale\" or .policy==\"direct\")' '$D'"
check "online devices are listed first" "jq -e '[.devices[].online] as \$o | \$o == (\$o|sort|reverse)' '$D'"
check "no duplicate MACs" "jq -e '[.devices[].mac] | length == (unique|length)' '$D'"

echo "text output"
check "status runs" "$RUN 'ts-devices status' | grep -q Health"
check "devices runs" "$RUN 'ts-devices devices' | grep -q MAC"
check "unknown option is refused" "! $RUN 'ts-devices status --nope'"

echo "LuCI adapter (rpcd)"
if r '[ -x /usr/libexec/rpcd/ts-devices ]'; then
	check "lists its methods as JSON" "$RUN '/usr/libexec/rpcd/ts-devices list' | jq -e 'keys == [\"get_devices\",\"get_status\",\"set_config\",\"set_device\"]'"
	check "ubus object is registered" "$RUN 'ubus list ts-devices' | grep -q ts-devices"
	check "get_status through ubus matches the engine" "[ \"\$($RUN 'ubus call ts-devices get_status' | jq -S .)\" = \"\$($RUN 'ts-devices status --json' | jq -S .)\" ]"
	check "bad MAC is refused with an error object" "$RUN 'echo {\\\"mac\\\":\\\"nope\\\",\\\"policy\\\":\\\"direct\\\"} | /usr/libexec/rpcd/ts-devices call set_device' | jq -e '.err_code == -1'"
	check "shell text in a value is never run" "$RUN 'echo {\\\"mac\\\":\\\"x; touch /tmp/tsd-pwn\\\",\\\"policy\\\":\\\"direct\\\"} | /usr/libexec/rpcd/ts-devices call set_device >/dev/null; [ ! -e /tmp/tsd-pwn ]'"
else
	echo "  (not installed: skipped)"
fi

echo "exit-node states (fake tailscale/uci, nothing is changed)"
T=$WORK/fake.sh
cat > "$T" <<'REMOTE'
mkdir -p /tmp/tsd-fake; REAL=$(which uci)
cat > /tmp/tsd-fake/uci <<U
#!/bin/sh
case "\$*" in
 *tailscale.settings.enabled*) echo "\${FK_EN:-1}"; exit 0;;
 *tailscale.settings.exit_node_ip*) [ -n "\${FK_IP-x}" ] && echo "\${FK_IP-100.64.0.1}"; exit 0;;
esac
exec $REAL "\$@"
U
cat > /tmp/tsd-fake/pidof <<'U'
#!/bin/sh
[ "$1" = tailscaled ] && { [ "${FK_PID:-1}" = 1 ] && echo 1; exit $((1 - ${FK_PID:-1})); }
exec /bin/pidof "$@"
U
cat > /tmp/tsd-fake/tailscale <<'U'
#!/bin/sh
case "$FK_TS" in
 empty) exit 1;;
 conn) echo '{"BackendState":"Starting"}';;
 noexit) echo '{"BackendState":"Running","Peer":{}}';;
 down) echo '{"BackendState":"Running","ExitNodeStatus":{"ID":"abc","Online":false,"TailscaleIPs":["100.64.0.1/32","fd7a::1/128"]},"Peer":{"k":{"ID":"abc","HostName":"my \"node\""}}}';;
 up) echo '{"BackendState":"Running","ExitNodeStatus":{"ID":"abc","Online":true,"TailscaleIPs":["100.64.0.1/32","fd7a::1/128"]},"Peer":{"k":{"ID":"abc","HostName":"gw"}}}';;
esac
U
chmod +x /tmp/tsd-fake/*
for v in "FK_EN=0" "FK_PID=0" "FK_IP=" "FK_TS=noexit" "FK_TS=empty" "FK_TS=conn" "FK_TS=down" "FK_TS=up"; do
	echo "$v $(env "$v" PATH=/tmp/tsd-fake:$PATH ts-devices status --json | tr -d '\n' |
		jsonfilter -e '@.health.exit_node.state' -e '@.health.exit_node.ip' -e '@.health.exit_node.name')" | tr '\n' ' '; echo
done
rm -rf /tmp/tsd-fake
REMOTE
OUT=$(r 'sh -s' < "$T")
echo "$OUT" | sed 's/^/        /'
want() { echo "$OUT" | grep -qE "^$1 $2" && echo "  ok    $3" || { echo "  FAIL  $3"; FAIL=1; }; }
if r '[ -f /etc/glversion ]'; then
	# GL: Tailscale's switch and the exit node come from GL's settings
	want FK_EN=0 off "Tailscale switched off"
	want FK_IP= no_exit_node "no exit node chosen"
else
	# plain OpenWrt: from Tailscale itself (its service enabled or not)
	want FK_PID=0 '(off|not_running)' "tailscaled not running"
	want FK_TS=noexit no_exit_node "no exit node chosen"
fi
want FK_TS=empty no_answer "Tailscale gives no answer"
want FK_TS=conn not_ready "Tailscale still connecting"
want FK_TS=down 'offline 100.64.0.1 my "node"' "exit node offline (name with quotes survives)"
want FK_TS=up 'online 100.64.0.1 gw' "exit node online"

[ $FAIL = 0 ] && echo "all tests passed" || { echo "FAILED"; exit 1; }
