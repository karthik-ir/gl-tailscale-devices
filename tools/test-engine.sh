#!/bin/sh
# Test the installed engine on the router. Read-only: it never changes any
# configuration. Fake `tailscale` and `uci` binaries on a temporary PATH
# stand in for the different exit-node states.
#   usage: tools/test-engine.sh [router]      (needs jq on this machine)
set -u
ROUTER=${1:-root@192.168.8.1}
command -v jq >/dev/null || { echo "jq is needed on this machine" >&2; exit 2; }
r() { ssh -o BatchMode=yes -o ConnectTimeout=5 -o LogLevel=ERROR "$ROUTER" "$@"; }
FAIL=0
check() { # check <name> <command that succeeds when the test passes>
	if sh -c "$2" >/dev/null 2>&1; then echo "  ok    $1"; else echo "  FAIL  $1"; FAIL=1; fi
}

echo "status --json"
S=$(r 'ts-devices status --json')
check "is valid JSON" "echo '$S' | jq -e . "
check "has the settings and health fields" "echo '$S' | jq -e '(.enabled|type==\"boolean\") and (.default_policy|type==\"string\") and (.healthy|type==\"boolean\") and (.warnings|type==\"array\") and (.health.rules|type==\"array\") and (.health.exit_node.state|type==\"string\")'"

echo "devices --json"
D=$(r 'ts-devices devices --json')
check "is valid JSON" "echo '$D' | jq -e ."
check "every device has the expected fields" "echo '$D' | jq -e '.devices|all(.mac|test(\"^([0-9A-F]{2}:){5}[0-9A-F]{2}\$\"))'"
check "policies are tailscale or direct" "echo '$D' | jq -e '.devices|all(.policy==\"tailscale\" or .policy==\"direct\")'"
check "online devices are listed first" "echo '$D' | jq -e '[.devices[].online] as \$o | \$o == (\$o|sort|reverse)'"
check "no duplicate MACs" "echo '$D' | jq -e '[.devices[].mac] | length == (unique|length)'"

echo "text output"
check "status runs" "ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER 'ts-devices status' | grep -q Health"
check "devices runs" "ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER 'ts-devices devices' | grep -q MAC"
check "unknown option is refused" "! ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER 'ts-devices status --nope'"

echo "LuCI adapter (rpcd)"
if r '[ -x /usr/libexec/rpcd/ts-devices ]'; then
	check "lists its methods as JSON" "ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER '/usr/libexec/rpcd/ts-devices list' | jq -e 'keys == [\"get_devices\",\"get_status\",\"set_config\",\"set_device\"]'"
	check "ubus object is registered" "ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER 'ubus list ts-devices' | grep -q ts-devices"
	check "get_status through ubus matches the engine" "[ \"\$(ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER 'ubus call ts-devices get_status' | jq -S .)\" = \"\$(ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER 'ts-devices status --json' | jq -S .)\" ]"
	check "bad MAC is refused with an error object" "ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER 'echo {\\\"mac\\\":\\\"nope\\\",\\\"policy\\\":\\\"direct\\\"} | /usr/libexec/rpcd/ts-devices call set_device' | jq -e '.err_code == -1'"
	check "shell text in a value is never run" "ssh -o BatchMode=yes -o LogLevel=ERROR $ROUTER 'echo {\\\"mac\\\":\\\"x; touch /tmp/tsd-pwn\\\",\\\"policy\\\":\\\"direct\\\"} | /usr/libexec/rpcd/ts-devices call set_device >/dev/null; [ ! -e /tmp/tsd-pwn ]'"
else
	echo "  (not installed: skipped)"
fi

echo "exit-node states (fake tailscale/uci, nothing is changed)"
T=$(mktemp)
trap 'rm -f "$T"' EXIT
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
cat > /tmp/tsd-fake/tailscale <<'U'
#!/bin/sh
case "$FK_TS" in
 empty) exit 1;;
 conn) echo '{"BackendState":"Starting"}';;
 down) echo '{"BackendState":"Running","ExitNodeStatus":{"ID":"abc","Online":false},"Peer":{"k":{"ID":"abc","HostName":"my \"node\""}}}';;
 up) echo '{"BackendState":"Running","ExitNodeStatus":{"ID":"abc","Online":true},"Peer":{"k":{"ID":"abc","HostName":"gw"}}}';;
esac
U
chmod +x /tmp/tsd-fake/*
for v in "FK_EN=0" "FK_IP=" "FK_TS=empty" "FK_TS=conn" "FK_TS=down" "FK_TS=up"; do
	echo "$v $(env "$v" PATH=/tmp/tsd-fake:$PATH ts-devices status --json | tr -d '\n' | jsonfilter -e '@.health.exit_node.state' -e '@.health.exit_node.name')" | tr '\n' ' '; echo
done
rm -rf /tmp/tsd-fake
REMOTE
OUT=$(r 'sh -s' < "$T")
echo "$OUT" | sed 's/^/        /'
want() { echo "$OUT" | grep -q "^$1 $2" && echo "  ok    $3" || { echo "  FAIL  $3"; FAIL=1; }; }
want FK_EN=0 off "Tailscale switched off"
want FK_IP= no_exit_node "no exit node chosen"
want FK_TS=empty no_answer "Tailscale gives no answer"
want FK_TS=conn not_ready "Tailscale still connecting"
want FK_TS=down 'offline my "node"' "exit node offline (name with quotes survives)"
want FK_TS=up 'online gw' "exit node online"

[ $FAIL = 0 ] && echo "all tests passed" || { echo "FAILED"; exit 1; }
